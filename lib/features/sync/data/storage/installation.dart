import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:biometric_storage/biometric_storage.dart';
import 'package:cryptography/cryptography.dart';
import 'package:shinga/features/sync/data/storage/credentials.dart';
import 'package:shinga/features/sync/data/storage/custody_database.dart';
import 'package:shinga_cloud/shinga_cloud.dart';
import 'package:shinga_library/shinga_library.dart';
import 'package:sqlite3/sqlite3.dart';

/// The platform cannot tell permanent loss from an inaccessible installation.
/// Keep the entire installation until recovery or an explicit destructive reset.
final class UnavailableInstallation implements Exception {
  const UnavailableInstallation._();
}

/// Exclusive owner of the sync directory, authenticated records and native key.
final class SyncInstallation {
  SyncInstallation._(this._root, this._lease);

  final Directory _root;
  final Database _lease;
  CustodyDatabase? _database;
  BiometricStorageFile? _key;
  Directory? _profile;
  static final _identifier = RegExp(r'^shinga_sync_[0-9a-f]{32}$');
  Directory get _fence => Directory.fromUri(_root.uri.resolve('reset/'));

  /// Takes a nonblocking, process-scoped lease. Release only after host shutdown.
  static Future<SyncInstallation> acquire(Directory root) async {
    await root.create(recursive: true);
    final db = sqlite3.open(File.fromUri(root.uri.resolve('owner')).path);
    try {
      db.execute('BEGIN IMMEDIATE');
      return SyncInstallation._(root, db);
    } on Object {
      db.close();
      rethrow;
    }
  }

  /// Directory for the operational journal, separate from credentials.
  Directory get operational => Directory.fromUri(_profile!.uri.resolve('journal/'));

  Future<String?> _find() async {
    String? id;
    await for (final child in _root.list(followLinks: false)) {
      final name = child.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      if (child is File && const {'owner', 'owner-journal'}.contains(name) ||
          child is Directory && name == 'reset') {
        continue;
      }
      if (child is! Directory || !_identifier.hasMatch(name) || id != null) {
        throw TrustFailure.identity;
      }
      id = name;
    }
    return id;
  }

  static String _newId() {
    final rng = Random.secure();
    return 'shinga_sync_${List.generate(16, (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
  }

  Future<BiometricStorageFile> _native(String id) async => _key ??= await BiometricStorage()
      .getStorage(id, options: StorageFileInitOptions(authenticationRequired: false));

  Future<SecretKey> _load(String id, bool fresh) async {
    final native = await _native(id);
    var raw = await native.read();
    if (fresh) {
      if (raw != null) throw TrustFailure.identity;
      final rng = Random.secure();
      final value = base64Encode(Uint8List.fromList(List.generate(32, (_) => rng.nextInt(256))));
      await native.write(value);
      raw = await native.read();
      if (raw != value) throw const UnavailableInstallation._();
    }
    if (raw == null) throw const UnavailableInstallation._();
    if (raw.length != 44) throw TrustFailure.identity;
    try {
      final bytes = base64Decode(raw);
      if (bytes.length != 32 || base64Encode(bytes) != raw) throw TrustFailure.identity;
      return SecretKey(bytes);
    } on FormatException {
      throw TrustFailure.identity;
    }
  }

  /// Reopens only existing custody unless the user starts setup. A profile
  /// directory is the durable intent before any platform write. A prior intent
  /// with missing material must never take the first-use path.
  Future<SyncCredentials?> open(LibraryStore library, {required bool provision}) async {
    if (_fence.existsSync()) await reset(library);
    final prior = await _find();
    if (prior == null && !provision) return null;
    final id = prior ?? _newId();
    final profile = _profile = Directory.fromUri(_root.uri.resolve('$id/'));
    if (prior == null) await profile.create();
    final key = await _load(id, prior == null);
    final file = File.fromUri(profile.uri.resolve('credentials.sqlite'));
    if (prior != null && !file.existsSync()) throw TrustFailure.identity;
    final database = _database = CustodyDatabase(file, fresh: prior == null);
    return await SyncCredentials.open(database.custodyDao, id, key, fresh: prior == null);
  }

  /// Run only after host shutdown and explicit loss confirmation, or to finish
  /// an already fenced reset. Never removes published library content.
  Future<void> reset(LibraryStore library) async {
    final id = await _find();
    await _fence.create();
    await library.cancelDependencies();
    await _database?.close();
    _database = null;
    if (id != null) {
      final native = await _native(id);
      await native.delete();
      if (await native.read() != null) throw TrustFailure.storage;
      await Directory.fromUri(_root.uri.resolve('$id/')).delete(recursive: true);
      await native.dispose();
      _key = null;
    }
    _profile = null;
    await _fence.delete();
  }

  /// Release the native handle and database before relinquishing the lease.
  Future<void> close() async {
    try {
      await Future.wait<void>([
        if (_database case final db?) db.close(),
        if (_key case final key?) key.dispose().then<void>((_) {}),
      ]);
    } finally {
      _lease.close();
    }
  }
}
