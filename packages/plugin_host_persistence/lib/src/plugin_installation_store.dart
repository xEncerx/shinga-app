import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as path;
import 'package:plugin_host_persistence/src/plugin_database.dart';
import 'package:plugin_host_persistence/src/plugin_host_work_cancelled.dart';
import 'package:plugin_host_persistence/src/plugin_settings_dao.dart';
import 'package:plugin_host_persistence/src/plugin_storage_dao.dart';
import 'package:plugin_runtime/plugin_runtime.dart'
    show PluginCancellationToken, isPluginInstallationId;

/// The borrowed database collaborators belonging to one live installation.
///
/// A store action must await its database work before returning. It must not
/// retain this handle for later work or close [database]; the store owns closure.
final class PluginInstallationHandle {
  /// Binds DAOs to the same physical database lifetime.
  PluginInstallationHandle(this.database)
    : settings = PluginSettingsDao(database),
      storage = PluginStorageDao(database);

  /// The database whose closure settles this lifetime.
  final PluginDatabase database;

  /// Settings and ciphertext operations.
  final PluginSettingsDao settings;

  /// Ordinary namespace operations.
  final PluginStorageDao storage;
}

/// Owns installation discovery and single-flight, FIFO database lifetimes.
///
/// Operations for the same installation share one initialized database and run
/// in admission order, including after an earlier operation fails. Different
/// installations have independent queues and database files. A database closes
/// after two minutes without admitted work; later work awaits any ongoing close
/// before opening a new lifetime over the same durable file.
final class PluginInstallationStore {
  /// Uses the existing per-installation schema in [directory].
  PluginInstallationStore(this.directory);

  /// Location of installation databases and durable device metadata.
  final Directory directory;
  final Map<String, _InstallationLifetime> _entries = {};
  final Set<String> _retired = {};
  final Map<String, Future<void>> _retirements = {};
  Future<void>? _disposal;

  /// Rejects untrusted installation identities before any filesystem access.
  static void validateIdentity(String id) {
    if (!isPluginInstallationId(id)) {
      throw StateError('Invalid installation');
    }
  }

  /// Executes an admitted operation in installation FIFO order.
  ///
  /// Identity validation, disposal rejection and already-signalled cancellation
  /// occur synchronously, before admission or filesystem access. Queued work checks
  /// cancellation again before opening, after waiting for a close, and before
  /// calling [action]. Once started, [action] owns its transaction and cooperative
  /// cancellation policy; this scope neither interrupts it nor rolls it back.
  ///
  /// The returned future settles with [action]'s result or error. An action error
  /// does not prevent later admitted work from running.
  Future<T> execute<T>(
    String id,
    Future<T> Function(PluginInstallationHandle) action, {
    PluginCancellationToken? cancellationToken,
  }) {
    validateIdentity(id);
    if (_disposal != null) throw StateError('Installation store is disposed');
    if (_retired.contains(id)) throw StateError('Installation is retired');
    _checkWorkCancellation(cancellationToken);
    final entry = _entries.putIfAbsent(
      id,
      () => _InstallationLifetime(directory, id, _retireIdle),
    );
    return entry.execute(action, cancellationToken);
  }

  void _retireIdle(_InstallationLifetime entry) {
    if (identical(_entries[entry.id], entry)) _entries.remove(entry.id);
  }

  /// Invalidates ciphertext in every existing installation during admitted recovery.
  Future<void> invalidateSecrets() async {
    await directory.create(recursive: true);
    await for (final entity in directory.list()) {
      if (entity is! File ||
          !RegExp(r'^plugin_[a-f0-9]{32}\.sqlite$').hasMatch(path.basename(entity.path))) {
        continue;
      }
      final id = path.basename(entity.path).substring(7, 39);
      await execute(id, (handle) => handle.settings.deleteSecrets());
    }
  }

  /// Revokes new work, drains started transactions and physically removes SQLite.
  ///
  /// Failed closure retains its lifetime and prevents deletion on every retry.
  /// Failed deletion stays retired and can be retried during registry recovery.
  Future<void> retire(String id) {
    validateIdentity(id);
    if (_disposal != null) return Future.error(StateError('Installation store is disposed'));
    _retired.add(id);
    return _retirements.putIfAbsent(id, () async {
      try {
        final entry = _entries[id];
        await entry?.dispose();
        if (identical(_entries[id], entry)) _entries.remove(id);
        for (final suffix in ['', '-wal', '-shm', '-journal']) {
          final file = File(path.join(directory.path, 'plugin_$id.sqlite$suffix'));
          if (file.existsSync()) await file.delete();
        }
      } finally {
        unawaited(_retirements.remove(id));
      }
    });
  }

  /// Rejects new operations and awaits admitted work and physical database closure.
  ///
  /// Repeated calls return the same future, including when closure fails.
  Future<void> dispose() => _disposal ??= _dispose();

  Future<void> _dispose() async {
    final entries = _entries.values.toList(growable: false);
    await Future.wait([
      ...entries.map((entry) => entry.dispose()),
      ..._retirements.values,
    ]);
    _entries.clear();
  }
}

final class _InstallationLifetime {
  _InstallationLifetime(this.directory, this.id, this._retireIdle);

  final Directory directory;
  final String id;
  final void Function(_InstallationLifetime) _retireIdle;
  PluginInstallationHandle? _handle;
  Future<PluginInstallationHandle>? _opening;
  Future<void>? _closing;
  Future<void> _tail = Future<void>.value();
  Timer? _idle;
  Object? _closeFailure;
  late StackTrace? _closeStack;

  Future<T> execute<T>(
    Future<T> Function(PluginInstallationHandle) action,
    PluginCancellationToken? cancellationToken,
  ) {
    _idle?.cancel();
    _idle = null;
    final previous = _tail;
    final finished = Completer<void>();
    _tail = finished.future;
    return () async {
      try {
        await previous;
        _checkWorkCancellation(cancellationToken);
        final handle = await _open(cancellationToken);
        _checkWorkCancellation(cancellationToken);
        return await action(handle);
      } finally {
        finished.complete();
        if (identical(_tail, finished.future)) {
          if (_handle == null && _opening == null && _closing == null && _closeFailure == null) {
            _retireIdle(this);
          } else if (_handle != null) {
            _idle = Timer(const Duration(minutes: 2), () {
              _idle = null;
              if (!identical(_tail, finished.future)) return;
              _beginClose();
              final closing = _closing;
              if (closing != null) {
                unawaited(
                  closing.then((_) {
                    if (identical(_tail, finished.future) &&
                        _closeFailure == null &&
                        _handle == null &&
                        _opening == null) {
                      _retireIdle(this);
                    }
                  }),
                );
              }
            });
          }
        }
      }
    }();
  }

  Future<PluginInstallationHandle> _open(PluginCancellationToken? cancellationToken) async {
    final closing = _closing;
    if (closing != null) await closing;
    _checkWorkCancellation(cancellationToken);
    if (_closeFailure case final failure?) {
      Error.throwWithStackTrace(failure, _closeStack!);
    }
    if (_handle case final handle?) return handle;
    if (_opening case final opening?) return await opening;
    final opening = _createHandle();
    _opening = opening;
    try {
      return _handle = await opening;
    } finally {
      if (identical(_opening, opening)) _opening = null;
    }
  }

  Future<PluginInstallationHandle> _createHandle() async {
    await directory.create(recursive: true);
    final database = PluginDatabase(
      File(path.join(directory.path, 'plugin_$id.sqlite')),
      interceptor: Zone.current[#pluginHostStorageTransaction] as QueryInterceptor?,
    );
    final handle = PluginInstallationHandle(database);
    try {
      await handle.settings.ensureReady();
      return handle;
    } on Object {
      _handle = handle;
      _beginClose();
      await _closing;
      if (_closeFailure case final failure?) {
        Error.throwWithStackTrace(failure, _closeStack!);
      }
      rethrow;
    }
  }

  void _beginClose() {
    final handle = _handle;
    if (handle == null || _closing != null) return;
    _handle = null;
    _closing = () async {
      try {
        await handle.database.close();
      } on Object catch (error, stack) {
        _closeFailure = error;
        _closeStack = stack;
      } finally {
        _closing = null;
      }
    }();
  }

  Future<void> dispose() async {
    _idle?.cancel();
    _idle = null;
    await _tail;
    _idle?.cancel();
    _idle = null;
    _beginClose();
    await _closing;
    if (_closeFailure case final failure?) {
      Error.throwWithStackTrace(failure, _closeStack!);
    }
  }
}

void _checkWorkCancellation(PluginCancellationToken? cancellationToken) {
  if (cancellationToken?.isCancelled ?? false) throw const PluginHostWorkCancelled();
}
