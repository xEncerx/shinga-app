import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as path;
import 'package:plugin_host_persistence/src/plugin_host_failure.dart';
import 'package:plugin_host_persistence/src/plugin_host_work_cancelled.dart';
import 'package:plugin_runtime/plugin_runtime.dart'
    show PluginCancellationRegistration, PluginCancellationToken;

/// Owns the device key, encryption, durable recovery markers and secret admission.
final class DeviceSecretVault {
  /// Owns durable key metadata and the installation owner's invalidation action.
  DeviceSecretVault(this._directory, this._invalidateCiphertext, this._secureStorage);

  final Directory _directory;
  final Future<void> Function() _invalidateCiphertext;
  final FlutterSecureStorage _secureStorage;
  static const _keyName = 'plugin_device_key_v1';
  Future<void> _tail = Future<void>.value();
  Future<void>? _disposal;

  File get _initialized => File(path.join(_directory.path, 'key_initialized'));
  File get _recovering => File(path.join(_directory.path, 'recovery_pending'));

  /// Admits secret-affecting work before its installation operations.
  ///
  /// Ciphertext deletion is secret-affecting even when no plaintext or key is
  /// needed. Callers must release any read-only installation discovery scope
  /// before admission, then rediscover current state inside a new installation
  /// scope. Admission itself neither reads the key nor requires it to exist.
  ///
  /// Queued cancellation settles the caller promptly and drops its action,
  /// while retaining FIFO ordering for later work. Started actions own their
  /// cooperative cancellation and transaction policy.
  Future<T> admit<T>(
    Future<T> Function() action, {
    PluginCancellationToken? cancellationToken,
  }) {
    if (_disposal != null) throw StateError('Secret vault is disposed');
    final ticket = _VaultAdmission<T>(action, cancellationToken);
    final previous = _tail;
    _tail = ticket.finished;
    unawaited(ticket.run(previous));
    return ticket.result;
  }

  /// Reads the existing device key, failing closed on loss or pending recovery.
  Future<Uint8List> key({required bool create}) async {
    if (_recovering.existsSync()) throw const PluginKeyUnavailable();
    final String? stored;
    try {
      stored = await _secureStorage.read(key: _keyName);
    } on Object {
      throw const PluginKeyUnavailable();
    }
    if (stored != null) {
      final key = _decodeKey(stored);
      if (key != null) return key;
      throw const PluginKeyUnavailable();
    }
    if (_initialized.existsSync() || !create) throw const PluginKeyUnavailable();
    await _directory.create(recursive: true);
    await _initialized.writeAsString('v1', flush: true);
    final generated = _randomBytes(32);
    try {
      await _secureStorage.write(key: _keyName, value: base64Encode(generated));
    } on Object {
      throw const PluginKeyUnavailable();
    }
    return generated;
  }

  Uint8List? _decodeKey(String encoded) {
    try {
      final bytes = base64Decode(encoded);
      return bytes.length == 32 ? bytes : null;
    } on FormatException {
      return null;
    }
  }

  /// Encrypts with the existing installation/setting authenticated framing.
  Future<DeviceCiphertext> seal(String id, String setting, String value) async {
    final deviceKey = await key(create: true);
    final nonce = _randomBytes(12);
    final box = await AesGcm.with256bits().encrypt(
      utf8.encode(value),
      secretKey: SecretKey(deviceKey),
      nonce: nonce,
      aad: utf8.encode('$id:$setting'),
    );
    final sealed = Uint8List(12 + box.cipherText.length + 16);
    sealed
      ..setRange(0, 12, box.nonce)
      ..setRange(12, sealed.length - 16, box.cipherText)
      ..setRange(sealed.length - 16, sealed.length, box.mac.bytes);
    return DeviceCiphertext._(sealed.asUnmodifiableView());
  }

  /// Decrypts only under a demonstrably available initialized key.
  Future<String> unseal(String id, String setting, Uint8List sealed) async {
    final deviceKey = await key(create: false);
    if (sealed.length < 28) throw const PluginKeyUnavailable();
    try {
      final captured = Uint8List.fromList(sealed).asUnmodifiableView();
      final box = SecretBox(
        Uint8List.sublistView(captured, 12, captured.length - 16),
        nonce: Uint8List.sublistView(captured, 0, 12),
        mac: Mac(Uint8List.sublistView(captured, captured.length - 16)),
      );
      return utf8.decode(
        await AesGcm.with256bits().decrypt(
          box,
          secretKey: SecretKey(deviceKey),
          aad: utf8.encode('$id:$setting'),
        ),
      );
    } on Object {
      throw const PluginKeyUnavailable();
    }
  }

  /// Resumes durable confirmed recovery, preserving marker and rotation policy.
  Future<void> recoverLostKey({required bool confirmed}) async {
    if (!confirmed) throw ArgumentError('Explicit confirmation is required');
    await admit(() async {
      await _directory.create(recursive: true);
      if (!_recovering.existsSync()) {
        if (!_initialized.existsSync()) throw const PluginKeyUnavailable();
        final String? stored;
        try {
          stored = await _secureStorage.read(key: _keyName);
        } on Object {
          throw const PluginKeyUnavailable();
        }
        if (stored != null && _decodeKey(stored) != null) throw const PluginKeyUnavailable();
        await _recovering.writeAsString('v1', flush: true);
      }
      await _invalidateCiphertext();
      try {
        await _secureStorage.delete(key: _keyName);
        final generated = _randomBytes(32);
        await _secureStorage.write(key: _keyName, value: base64Encode(generated));
      } on Object {
        throw const PluginKeyUnavailable();
      }
      await _recovering.delete();
    });
  }

  /// Completes only an already-confirmed durable recovery.
  Future<void> finishPendingRecovery() async {
    if (_recovering.existsSync()) await recoverLostKey(confirmed: true);
  }

  /// Waits for admitted key and recovery work without closing installation state.
  Future<void> dispose() => _disposal ??= _tail;
}

final class _VaultAdmission<T> {
  _VaultAdmission(this._action, PluginCancellationToken? cancellationToken) {
    _registration = cancellationToken?.register(_cancel);
  }

  Future<T> Function()? _action;
  PluginCancellationRegistration? _registration;
  final _result = Completer<T>();
  final _finished = Completer<void>();

  Future<T> get result => _result.future;
  Future<void> get finished => _finished.future;

  void _cancel() {
    _action = null;
    _registration?.unregister();
    _registration = null;
    if (!_result.isCompleted) {
      _result.completeError(const PluginHostWorkCancelled());
    }
  }

  Future<void> run(Future<void> previous) async {
    try {
      await previous;
      final action = _action;
      _action = null;
      if (action == null) return;
      final value = await action();
      if (!_result.isCompleted) _result.complete(value);
    } on Object catch (error, stackTrace) {
      if (!_result.isCompleted) _result.completeError(error, stackTrace);
    } finally {
      _registration?.unregister();
      _registration = null;
      _finished.complete();
    }
  }
}

/// Owned immutable authenticated ciphertext minted only by successful encryption.
final class DeviceCiphertext {
  DeviceCiphertext._(this.bytes);

  /// The established nonce/ciphertext/tag frame with no writable byte aliases.
  final Uint8List bytes;
}

Uint8List _randomBytes(int length) {
  final random = Random.secure();
  final bytes = Uint8List(length);
  for (var index = 0; index < length; index++) {
    bytes[index] = random.nextInt(256);
  }
  return bytes;
}
