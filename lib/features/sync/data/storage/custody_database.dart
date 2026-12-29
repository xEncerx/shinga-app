import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/isolate.dart';
import 'package:drift/native.dart';
import 'package:shinga_cloud/shinga_cloud.dart';

part 'custody_database.g.dart';

/// One authenticated value per purpose, including explicitly empty slots.
@DataClassName('SealedRecord')
class CustodyRecords extends Table {
  /// Fixed record purpose, independent of the member's identity.
  TextColumn get slot => text()();

  /// Monotonically increasing within this installation and slot.
  IntColumn get generation => integer().customConstraint('NOT NULL CHECK (generation > 0)')();

  /// Ciphertext, nonce and authentication tag only.
  BlobColumn get payload => blob().check(payload.length.isBetweenValues(28, 65536))();

  @override
  Set<Column<Object>> get primaryKey => {slot};
}

/// Owns the initial publication and conditional generation transitions.
@DriftAccessor(tables: [CustodyRecords])
final class CustodyDao extends DatabaseAccessor<CustodyDatabase> with _$CustodyDaoMixin {
  /// Borrows the enclosing connection.
  CustodyDao(super.attachedDatabase);

  // Only definite corruption of this dedicated database is evidence of
  // installation loss. Preserve locks, I/O and disk exhaustion for retry.
  Future<T> _custody<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on Exception catch (error) {
      Object cause = error;
      while (cause is DriftRemoteException) {
        cause = cause.remoteCause;
      }
      if (cause case SqliteException(resultCode: 11 || 26)) throw TrustFailure.identity;
      rethrow;
    }
  }

  /// Creates all authenticated slots together, before any authority is used.
  Future<void> initialize(List<SealedRecord> records) => _custody(
    () => transaction(() async {
      for (final record in records) {
        await into(custodyRecords).insert(record);
      }
    }),
  );

  /// Missing rows are never empty slots.
  Future<SealedRecord> record(String slot) => _custody(
    () async =>
        await (select(custodyRecords)..where((t) => t.slot.equals(slot))).getSingleOrNull() ??
        (throw TrustFailure.identity),
  );

  /// Publish exactly one verified successor, rejecting a stale write.
  Future<void> publish(SealedRecord record) => _custody(() async {
    final count =
        await (update(custodyRecords)..where(
              (t) => t.slot.equals(record.slot) & t.generation.equals(record.generation - 1),
            ))
            .write(record);
    if (count != 1) throw TrustFailure.identity;
  });
}

/// Independent ciphertext database. No library, proxy or plugin records.
@DriftDatabase(tables: [CustodyRecords], daos: [CustodyDao])
final class CustodyDatabase extends _$CustodyDatabase {
  /// Opens a dedicated connection; caller closes it after the host.
  CustodyDatabase(File file, {required this.fresh})
    : super(NativeDatabase.createBackgroundConnection(file));

  /// Whether this connection owns a new installation intent.
  final bool fresh;

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      if (!fresh) throw TrustFailure.identity;
      await m.createAll();
    },
    onUpgrade: (_, _, _) async => throw TrustFailure.identity,
    beforeOpen: (details) async {
      if (details.wasCreated != fresh) throw TrustFailure.identity;
      await customStatement('PRAGMA synchronous=FULL');
      await customStatement('PRAGMA secure_delete=ON');
    },
  );
}
