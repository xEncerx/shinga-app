part of 'package:shinga/data/database/app_database.dart';

/// A coherent persisted projection, without domain decoding in the DAO.
final class StoredLibraryEntry {
  /// Retains one copy of the provider payload regardless of override count.
  const StoredLibraryEntry(this.entry, this.snapshot, this.state, this.overrides);

  /// Membership identity and current references.
  final LibraryEntryRow entry;

  /// Complete original provider payload.
  final LibrarySnapshotRow snapshot;

  /// Membership-owned personal values.
  final LibraryUserStateRow state;

  /// Encoded field/value object from SQLite's typed JSON aggregate.
  final String overrides;
}

/// Queries membership aggregates with typed joins and native committed watches.
@DriftAccessor(
  tables: [
    LibraryEntriesTable,
    LibrarySnapshotsTable,
    LibraryUserStateTable,
    LibraryOverridesTable,
    LibrarySnapshotRetentionsTable,
  ],
)
final class LibraryEntriesDao extends DatabaseAccessor<AppDatabase> with _$LibraryEntriesDaoMixin {
  /// Shares the app database connection and its transaction context.
  LibraryEntriesDao(super.attachedDatabase);

  ({JoinedSelectStatement<HasResultSet, dynamic> query, Expression<String> overrides})
  _projection() {
    final overrides = subqueryExpression<String>(
      selectOnly(libraryOverridesTable)
        ..addColumns([
          jsonGroupObject({libraryOverridesTable.field: libraryOverridesTable.value}),
        ])
        ..where(libraryOverridesTable.entryId.equalsExp(libraryEntriesTable.id)),
    );
    final query = select(libraryEntriesTable).join([
      innerJoin(
        librarySnapshotsTable,
        librarySnapshotsTable.id.equalsExp(libraryEntriesTable.snapshotId),
      ),
      innerJoin(
        libraryUserStateTable,
        libraryUserStateTable.entryId.equalsExp(libraryEntriesTable.id),
      ),
    ])..addColumns([overrides]);
    return (query: query, overrides: overrides);
  }

  StoredLibraryEntry _stored(TypedResult row, Expression<String> overrides) => StoredLibraryEntry(
    row.readTable(libraryEntriesTable),
    row.readTable(librarySnapshotsTable),
    row.readTable(libraryUserStateTable),
    row.read(overrides)!,
  );

  /// Reads one coherent local aggregate with no per-field queries.
  Future<StoredLibraryEntry?> getEntry(String id) async {
    final projection = _projection();
    projection.query.where(libraryEntriesTable.id.equals(id));
    final rows = await projection.query.get();
    return rows.isEmpty ? null : _stored(rows.single, projection.overrides);
  }

  /// Watches one coherent membership, including its removal.
  Stream<StoredLibraryEntry?> watchEntry(String id) {
    final projection = _projection();
    projection.query.where(libraryEntriesTable.id.equals(id));
    return projection.query.watch().map(
      (rows) => rows.isEmpty ? null : _stored(rows.single, projection.overrides),
    );
  }

  /// Reads stable creation order through one joined statement.
  Future<List<StoredLibraryEntry>> getAll() async {
    final projection = _projection();
    projection.query.orderBy([
      OrderingTerm.asc(libraryEntriesTable.createdAt),
      OrderingTerm.asc(libraryEntriesTable.id),
    ]);
    return (await projection.query.get()).map((row) => _stored(row, projection.overrides)).toList();
  }

  /// Native watches include the scalar override subquery's table dependency.
  Stream<List<StoredLibraryEntry>> watchAll() {
    final projection = _projection();
    projection.query.orderBy([
      OrderingTerm.asc(libraryEntriesTable.createdAt),
      OrderingTerm.asc(libraryEntriesTable.id),
    ]);
    return projection.query.watch().map(
      (rows) => rows.map((row) => _stored(row, projection.overrides)).toList(),
    );
  }

  ({JoinedSelectStatement<HasResultSet, dynamic> query, Expression<String> overrides}) _filtered(
    LibraryQuery filter,
    int limit,
  ) {
    final projection = _projection();
    if (filter.bookmarkId case final id?) {
      projection.query.where(libraryEntriesTable.bookmarkId.equals(id));
    }
    if (filter.favoriteOnly) projection.query.where(libraryUserStateTable.favorite.equals(true));
    final text = normalizeLibraryText(filter.text);
    if (text.isNotEmpty) projection.query.where(_LibraryNameMatch(text));
    final value = _sortValue(filter);
    projection.query
      ..orderBy([
        OrderingTerm.asc(value.isNull()),
        OrderingTerm(
          expression: value,
          mode: filter.sort.direction == LibrarySortDirection.ascending
              ? OrderingMode.asc
              : OrderingMode.desc,
        ),
        OrderingTerm.asc(libraryEntriesTable.id),
      ])
      ..limit(limit);
    return projection;
  }

  Expression<Object> _sortValue(LibraryQuery filter) => switch (filter.sort) {
    LibraryUpdatedSort() => libraryEntriesTable.updatedAt,
    LibraryRatingSort() => libraryUserStateTable.rating,
    LibraryYearSort() => CustomExpression<int>(
      "CAST(substr(json_extract(${_effectiveField('publicationStart')}, '\$'), 1, 4) AS INTEGER)",
    ),
    LibraryTitleSort() => FunctionCallExpression<String>('library_lower', [
      FunctionCallExpression<String>('library_title', [
        CustomExpression<String>(_effectiveField('title')),
        Variable<String>(filter.locale),
      ]),
    ]),
  };

  /// Reads one bounded prefix through the same SQL builder as native watches.
  Future<List<StoredLibraryEntry>> readQuery(LibraryQuery filter, {required int limit}) async {
    final projection = _filtered(filter, limit);
    return (await projection.query.get()).map((row) => _stored(row, projection.overrides)).toList();
  }

  /// Observes coherent bounded prefixes for non-browser domain consumers.
  Stream<List<StoredLibraryEntry>> watchQuery(LibraryQuery filter, {required int limit}) {
    final projection = _filtered(filter, limit);
    return projection.query.watch().map(
      (rows) => rows.map((row) => _stored(row, projection.overrides)).toList(),
    );
  }

  /// Emits native table invalidation hints without SELECTs or title decoding.
  ///
  /// Drift may forward affected tables after rollback, so a hint is not proof
  /// of a successful commit. Reads remain the authority for committed state.
  Stream<void> watchInvalidation() => attachedDatabase
      .tableUpdates(
        TableUpdateQuery.onAllTables([
          libraryEntriesTable,
          librarySnapshotsTable,
          libraryUserStateTable,
          libraryOverridesTable,
        ]),
      )
      .map((_) {});

  /// Resolves a bounded group of logical source keys with one actual SELECT.
  Future<List<StoredLibraryEntry>> getByKeys(List<LibraryKey> keys) async {
    if (keys.isEmpty) return const [];
    final projection = _projection();
    projection.query.where(_keyMatch(keys, 0, keys.length));
    return (await projection.query.get()).map((row) => _stored(row, projection.overrides)).toList();
  }

  /// Watches lightweight bookmark overlays with a bounded number of variables.
  Stream<Map<LibraryKey, String>> watchBookmarkRefs(List<LibraryKey> keys) =>
      Stream.multi((events) {
        if (keys.isEmpty) {
          events
            ..addSync(const {})
            ..closeSync();
          return;
        }
        final chunks = <int, Map<LibraryKey, String>>{};
        final subscriptions = <StreamSubscription<List<LibraryEntryRow>>>[];
        final count = (keys.length + 399) ~/ 400;
        for (var start = 0; start < keys.length; start += 400) {
          final index = start ~/ 400;
          final batch = keys.skip(start).take(400).toList();
          final query = select(libraryEntriesTable)
            ..where((row) => _keyMatch(batch, 0, batch.length));
          subscriptions.add(
            query.watch().listen((rows) {
              chunks[index] = {
                for (final row in rows) LibraryKey(row.pluginId, row.titleId): row.bookmarkId,
              };
              if (chunks.length == count) {
                events.addSync(Map.unmodifiable({for (final chunk in chunks.values) ...chunk}));
              }
            }, onError: events.addErrorSync),
          );
        }
        events.onCancel = () async {
          await Future.wait(subscriptions.map((subscription) => subscription.cancel()));
        };
      });

  Expression<bool> _keyMatch(List<LibraryKey> keys, int start, int end) {
    if (end - start == 1) {
      final key = keys[start];
      return libraryEntriesTable.pluginId.equals(key.pluginId) &
          libraryEntriesTable.titleId.equals(key.titleId);
    }
    final middle = start + (end - start) ~/ 2;
    return _keyMatch(keys, start, middle) | _keyMatch(keys, middle, end);
  }

  /// Reads binding/revision data without decoding source metadata.
  Future<LibraryEntryRow?> membership(String id) =>
      (select(libraryEntriesTable)..where((row) => row.id.equals(id))).getSingleOrNull();

  /// Checks logical-key occupancy inside the owning publication transaction.
  Future<LibraryEntryRow?> byKey(LibraryKey key) =>
      (select(libraryEntriesTable)
            ..where((row) => row.pluginId.equals(key.pluginId) & row.titleId.equals(key.titleId)))
          .getSingleOrNull();

  /// Inserts a complete immutable provider snapshot.
  Future<void> insertSnapshot(LibrarySnapshotsTableCompanion row) async {
    await into(librarySnapshotsTable).insert(row);
  }

  /// Publishes membership and initial personal state in the caller's transaction.
  Future<void> insertMembership(LibraryEntriesTableCompanion row) async {
    await into(libraryEntriesTable).insert(row);
    await into(libraryUserStateTable)
        .insert(LibraryUserStateTableCompanion.insert(entryId: row.id.value));
  }

  /// Applies only explicitly present membership fields.
  Future<int> updateMembership(String id, LibraryEntriesTableCompanion patch) =>
      (update(libraryEntriesTable)..where((row) => row.id.equals(id))).write(patch);

  /// Increments the currently stored revision, not a consumer's stale copy.
  Future<LibraryEntryRow?> touch(String id, DateTime now) async {
    await (update(libraryEntriesTable)..where((row) => row.id.equals(id))).write(
      LibraryEntriesTableCompanion.custom(
        revision: libraryEntriesTable.revision + const Constant(1),
        updatedAt: Variable(now),
      ),
    );
    return await membership(id);
  }

  /// Updates one or more explicitly present personal values.
  Future<void> updateState(String id, LibraryUserStateTableCompanion patch) async {
    await (update(libraryUserStateTable)..where((row) => row.entryId.equals(id))).write(patch);
  }

  /// Replaces one explicit override, retaining independent fields.
  Future<void> putOverride(LibraryOverridesTableCompanion row) async {
    await into(libraryOverridesTable).insertOnConflictUpdate(row);
  }

  /// Resets only the requested field to the latest source snapshot.
  Future<void> removeOverride(String id, String field) async {
    await (delete(
      libraryOverridesTable,
    )..where((row) => row.entryId.equals(id) & row.field.equals(field))).go();
  }

  /// Cascades only membership-dependent personal values/overrides.
  Future<void> removeMembership(String id) async {
    await (delete(libraryEntriesTable)..where((row) => row.id.equals(id))).go();
  }

  /// Reads affected memberships before atomic dictionary reassignment.
  Future<List<LibraryEntryRow>> inBookmark(String id) =>
      (select(libraryEntriesTable)..where((row) => row.bookmarkId.equals(id))).get();

  /// Reassigns the affected group with field-scoped revision increments.
  Future<void> reassignBookmark(String from, String to, DateTime now) async {
    await (update(libraryEntriesTable)..where((row) => row.bookmarkId.equals(from))).write(
      LibraryEntriesTableCompanion.custom(
        bookmarkId: Variable(to),
        revision: libraryEntriesTable.revision + const Constant(1),
        updatedAt: Variable(now),
      ),
    );
  }

  /// Reclaims provider snapshots after their last persistent owner disappears.
  Future<void> collectSnapshots() async {
    await (delete(librarySnapshotsTable)..where(
          (snapshot) =>
              notExistsQuery(
                select(libraryEntriesTable)
                  ..where((entry) => entry.snapshotId.equalsExp(snapshot.id)),
              ) &
              notExistsQuery(
                select(librarySnapshotRetentionsTable)
                  ..where((owner) => owner.snapshotId.equalsExp(snapshot.id)),
              ),
        ))
        .go();
  }
}

/// Owns dictionary queries without domain localization or presentation mapping.
@DriftAccessor(tables: [LibraryBookmarksTable])
final class LibraryBookmarksDao extends DatabaseAccessor<AppDatabase>
    with _$LibraryBookmarksDaoMixin {
  /// Uses the same connection as membership publications.
  LibraryBookmarksDao(super.attachedDatabase);

  SimpleSelectStatement<LibraryBookmarksTable, LibraryBookmarkRow> _ordered() =>
      select(libraryBookmarksTable)
        ..orderBy([(row) => OrderingTerm.asc(row.sortOrder), (row) => OrderingTerm.asc(row.id)]);

  /// Reads persisted dictionary ordering.
  Future<List<LibraryBookmarkRow>> getAll() => _ordered().get();

  /// Watches real committed dictionary changes.
  Stream<List<LibraryBookmarkRow>> watchAll() => _ordered().watch();

  /// Checks an existing dictionary identity.
  Future<LibraryBookmarkRow?> getBookmark(String id) =>
      (select(libraryBookmarksTable)..where((row) => row.id.equals(id))).getSingleOrNull();

  /// Creates a user-owned dictionary row.
  Future<void> insertBookmark(LibraryBookmarksTableCompanion row) async {
    await into(libraryBookmarksTable).insert(row);
  }

  /// Updates only explicit presentation values and advances the current revision.
  Future<LibraryBookmarkRow?> edit(
    String id,
    LibraryBookmarksTableCompanion patch,
    DateTime now,
  ) async {
    await (update(libraryBookmarksTable)..where((row) => row.id.equals(id))).write(patch);
    await (update(libraryBookmarksTable)..where((row) => row.id.equals(id))).write(
      LibraryBookmarksTableCompanion.custom(
        revision: libraryBookmarksTable.revision + const Constant(1),
        updatedAt: Variable(now),
      ),
    );
    return await getBookmark(id);
  }

  /// Deletes only after the repository has reassigned memberships.
  Future<void> removeBookmark(String id) async {
    await (delete(libraryBookmarksTable)..where((row) => row.id.equals(id))).go();
  }
}

/// Queries durable publication markers, ready files and explicit retention owners.
@DriftAccessor(
  tables: [
    LibraryAssetsTable,
    LibraryAssetOperationsTable,
    LibraryAssetRetentionsTable,
    LibraryOverridesTable,
  ],
)
final class LibraryAssetsDao extends DatabaseAccessor<AppDatabase> with _$LibraryAssetsDaoMixin {
  /// Shares transactions with cover-reference publication.
  LibraryAssetsDao(super.attachedDatabase);

  /// Lists interrupted or unfinished preparations.
  Future<List<LibraryAssetOperationRow>> operations() => select(libraryAssetOperationsTable).get();

  /// Lists ready immutable assets.
  Future<List<LibraryAssetRow>> ready() => select(libraryAssetsTable).get();

  /// Looks up a portable ready identity.
  Future<LibraryAssetRow?> asset(String id) =>
      (select(libraryAssetsTable)..where((row) => row.id.equals(id))).getSingleOrNull();

  /// Protects an ID before any filesystem preparation.
  Future<void> beginOperation(String id, DateTime now) async {
    await into(libraryAssetOperationsTable)
        .insert(LibraryAssetOperationsTableCompanion.insert(assetId: id, startedAt: now));
  }

  /// Removes a preparation marker in the publishing transaction or recovery.
  Future<void> endOperation(String id) async {
    await (delete(libraryAssetOperationsTable)..where((row) => row.assetId.equals(id))).go();
  }

  /// Publishes validated ready metadata only after file publication.
  Future<void> insertAsset(LibraryAssetsTableCompanion row) async {
    await into(libraryAssetsTable).insert(row);
  }

  /// Reads only assets with no persistent or in-flight owner.
  Future<List<LibraryAssetRow>> orphans() =>
      (select(libraryAssetsTable)..where(
            (asset) =>
                notExistsQuery(
                  select(libraryOverridesTable)..where((row) => row.assetId.equalsExp(asset.id)),
                ) &
                notExistsQuery(
                  select(libraryAssetRetentionsTable)
                    ..where((row) => row.assetId.equalsExp(asset.id)),
                ) &
                notExistsQuery(
                  select(libraryAssetOperationsTable)
                    ..where((row) => row.assetId.equalsExp(asset.id)),
                ),
          ))
          .get();

  /// Removes metadata before the filesystem collector removes unbound bytes.
  Future<void> removeAssets(Iterable<String> ids) async {
    await (delete(libraryAssetsTable)..where((row) => row.id.isIn(ids))).go();
  }
}

/// Owns portable aggregate revision/tombstone records, not a delivery framework.
@DriftAccessor(tables: [LibraryChangesTable])
final class LibraryChangesDao extends DatabaseAccessor<AppDatabase> with _$LibraryChangesDaoMixin {
  /// Participates in the caller's aggregate transaction.
  LibraryChangesDao(super.attachedDatabase);

  /// Atomically records the latest local aggregate revision.
  Future<void> put({
    required String kind,
    required String id,
    required int revision,
    required DateTime now,
    bool deleted = false,
  }) async {
    await into(libraryChangesTable).insertOnConflictUpdate(
      LibraryChangesTableCompanion.insert(
        entityKind: kind,
        entityId: id,
        revision: revision,
        deleted: deleted,
        updatedAt: now,
      ),
    );
  }

  /// Records a group reassignment without a statement per membership.
  Future<void> putAll(List<LibraryChangesTableCompanion> rows) =>
      batch((batch) => batch.insertAllOnConflictUpdate(libraryChangesTable, rows));
}

// SQL NULL (no override) inherits, whereas the JSON text 'null' explicitly clears.
String _effectiveField(String field) =>
    '(COALESCE((SELECT value FROM library_overrides '
    "WHERE entry_id = library_entries.id AND field = '$field'), "
    "json_quote(json_extract(library_snapshots.payload, '\$.fields.$field'))))";

/// Binds literal text while SQLite iterates only effective name values.
final class _LibraryNameMatch extends Expression<bool> {
  _LibraryNameMatch(this.text);
  final String text;

  @override
  void writeInto(GenerationContext context) {
    context.buffer.write('(');
    for (final (index, field) in ['title', 'alternativeTitles'].indexed) {
      if (index != 0) context.buffer.write(' OR ');
      context.buffer.write(
        'EXISTS (SELECT 1 FROM json_each(COALESCE( '
        '(SELECT value FROM library_overrides WHERE entry_id = library_entries.id '
        "AND field = '$field'), json_extract(library_snapshots.payload, '\$.fields.$field'))) "
        'WHERE instr(library_lower(CAST(value AS TEXT)), ',
      );
      Variable<String>(text).writeInto(context);
      context.buffer.write(') > 0)');
    }
    context.buffer.write(')');
  }
}
