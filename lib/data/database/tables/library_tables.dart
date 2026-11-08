part of 'package:shinga/data/database/app_database.dart';

/// Persists the editable membership dictionary without presentation identities.
@DataClassName('LibraryBookmarkRow')
class LibraryBookmarksTable extends Table {
  /// Stable application UUID.
  TextColumn get id => text()();

  /// Localized builtin identity, absent for custom bookmarks.
  TextColumn get builtinKey => text().nullable().unique()();

  /// Verbatim custom name or optional builtin replacement.
  TextColumn get nameOverride => text().nullable()();

  /// Unsigned ARGB color.
  IntColumn get argb => integer()();

  /// Application-owned icon identity.
  TextColumn get iconKey => text()();

  /// Editable dictionary order.
  IntColumn get sortOrder => integer()();

  /// Monotonic local revision.
  IntColumn get revision => integer()();

  /// UTC creation time.
  DateTimeColumn get createdAt => dateTime()();

  /// UTC mutation time.
  DateTimeColumn get updatedAt => dateTime()();

  @override
  String get tableName => 'library_bookmarks';

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<String> get customConstraints => [
    "CHECK (builtin_key IN ('reading','completed','dropped','planning'))",
    'CHECK (builtin_key IS NOT NULL OR name_override IS NOT NULL)',
    'CHECK (argb BETWEEN 0 AND 4294967295)',
    "CHECK (icon_key IN ('book','openBook','closedBook','library','bookmark','bookmarkOutline',"
        "'bookmarks','folder','folderOpen','archive','list','layers','check','tick','checkCircle',"
        "'clock','clockFilled','calendar','hourglass','play','pause','stop','replay','block',"
        "'heart','heartOutline','heartRounded','brokenHeart','brokenHeartFilled','star',"
        "'starOutline','starRounded','trophy','medal','award','crown','thumbUp','thumbDown',"
        "'smile','sad','fire','lightning','sun','moon','sparkles','ghost','skull','sword','swords',"
        "'shield','magicWand','magicWandOutline','rocket','globe','flower','leaf','coffee',"
        "'coffeeOutline','music','gamepad','paw','food','school','science','compass','palette',"
        "'movie','flag','pin','eye','eyeOff','lock','gift','diamond','diamondOutline','puzzle',"
        "'lightbulb','cloud','umbrella','anchor'))",
    'CHECK (revision > 0)',
  ];
}

/// Keeps complete immutable provider results apart from personal values.
@DataClassName('LibrarySnapshotRow')
class LibrarySnapshotsTable extends Table {
  /// Snapshot UUID retained by memberships or explicit owners.
  TextColumn get id => text()();

  /// Complete source metadata and execution attribution.
  TextColumn get payload => text()();

  /// UTC fetch completion time.
  DateTimeColumn get fetchedAt => dateTime()();

  @override
  String get tableName => 'library_snapshots';

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<String> get customConstraints => ['CHECK (json_valid(payload))'];
}

/// Describes ready immutable files without storing device paths in portable data.
@DataClassName('LibraryAssetRow')
class LibraryAssetsTable extends Table {
  /// Portable asset UUID.
  TextColumn get id => text()();

  /// Validated encoded byte count.
  IntColumn get byteLength => integer()();

  /// Validated intrinsic width.
  IntColumn get width => integer()();

  /// Validated intrinsic height.
  IntColumn get height => integer()();

  /// Supported image content format.
  TextColumn get format => text()();

  /// UTC publication time.
  DateTimeColumn get createdAt => dateTime()();

  @override
  String get tableName => 'library_assets';

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<String> get customConstraints => [
    'CHECK (byte_length > 0 AND width > 0 AND height > 0)',
    "CHECK (format IN ('png','jpeg','webp'))",
  ];
}

/// Owns membership identity and the current logical source binding.
@DataClassName('LibraryEntryRow')
@TableIndex(name: 'library_entries_bookmark', columns: {#bookmarkId})
@TableIndex(name: 'library_entries_snapshot', columns: {#snapshotId})
class LibraryEntriesTable extends Table {
  /// Stable membership UUID, distinct from provider identifiers.
  TextColumn get id => text()();

  /// Logical manifest identity, never an installation handle.
  TextColumn get pluginId => text()();

  /// Provider-local title identity.
  TextColumn get titleId => text()();

  /// Guards refreshes against transfer/removal races.
  IntColumn get bindingRevision => integer().withDefault(const Constant(1))();

  /// Required immutable source snapshot.
  TextColumn get snapshotId => text().references(LibrarySnapshotsTable, #id)();

  /// Required existing dictionary entry.
  TextColumn get bookmarkId => text().references(LibraryBookmarksTable, #id)();

  /// Monotonic membership revision.
  IntColumn get revision => integer()();

  /// UTC creation time.
  DateTimeColumn get createdAt => dateTime()();

  /// UTC mutation time.
  DateTimeColumn get updatedAt => dateTime()();

  @override
  String get tableName => 'library_entries';

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {pluginId, titleId},
  ];

  @override
  List<String> get customConstraints => ['CHECK (revision > 0 AND binding_revision > 0)'];
}

/// Personal values cannot outlive their owning membership.
@DataClassName('LibraryUserStateRow')
class LibraryUserStateTable extends Table {
  /// Membership owning every personal value.
  TextColumn get entryId =>
      text().references(LibraryEntriesTable, #id, onDelete: KeyAction.cascade)();

  /// Independent favorite marker.
  BoolColumn get favorite => boolean().withDefault(const Constant(false))();

  /// Optional personal integer rating, separate from source rating.
  IntColumn get rating => integer().nullable()();

  /// One plain-text note.
  TextColumn get note => text().withDefault(const Constant(''))();

  /// Verbatim chapter checkpoint.
  TextColumn get chapter => text().withDefault(const Constant(''))();

  /// Verbatim volume checkpoint.
  TextColumn get volume => text().withDefault(const Constant(''))();

  /// Verbatim saved URL, not replaced by source refresh.
  TextColumn get readUrl => text().nullable()();

  @override
  String get tableName => 'library_user_state';

  @override
  Set<Column<Object>> get primaryKey => {entryId};

  @override
  List<String> get customConstraints => [
    "CHECK (rating IS NULL OR (typeof(rating) = 'integer' AND rating BETWEEN 1 AND 10))",
  ];
}

/// Stores one explicit user override per editable field.
@DataClassName('LibraryOverrideRow')
@TableIndex(name: 'library_overrides_asset', columns: {#assetId})
class LibraryOverridesTable extends Table {
  /// Membership owning the user intent.
  TextColumn get entryId =>
      text().references(LibraryEntriesTable, #id, onDelete: KeyAction.cascade)();

  /// Stable editable field identity.
  TextColumn get field => text()();

  /// Encoded replacement, including JSON null for explicit clear.
  TextColumn get value => text()();

  /// Ready immutable file referenced only by a local-file cover.
  TextColumn get assetId => text().nullable().references(LibraryAssetsTable, #id)();

  @override
  String get tableName => 'library_overrides';

  @override
  Set<Column<Object>> get primaryKey => {entryId, field};

  @override
  List<String> get customConstraints => [
    "CHECK (field IN ('title','alternativeTitles','description','cover','authors','genres','categories','type','publicationStatus','publicationStart','publicationEnd','chapterCount','volumeCount'))",
    'CHECK (json_valid(value))',
    "CHECK (field != 'title' OR json_type(value) = 'object')",
    r"CHECK (((field != 'cover' AND asset_id IS NULL) OR (field = 'cover' AND ((json_type(value) = 'null' AND asset_id IS NULL) OR (json_extract(value,'$.kind') = 'url' AND json_type(value,'$.url') = 'text' AND asset_id IS NULL) OR (json_extract(value,'$.kind') = 'asset' AND asset_id IS NOT NULL AND json_extract(value,'$.assetId') = asset_id)))) IS TRUE)",
  ];
}

/// Portable dirty/tombstone metadata does not retain obsolete source payloads.
@DataClassName('LibraryChangeRow')
class LibraryChangesTable extends Table {
  /// Aggregate kind owning this revision.
  TextColumn get entityKind => text()();

  /// Portable aggregate identity.
  TextColumn get entityId => text()();

  /// Latest local revision.
  IntColumn get revision => integer()();

  /// Whether membership/dictionary identity was removed.
  BoolColumn get deleted => boolean()();

  /// UTC mutation time.
  DateTimeColumn get updatedAt => dateTime()();

  @override
  String get tableName => 'library_changes';

  @override
  Set<Column<Object>> get primaryKey => {entityKind, entityId};

  @override
  List<String> get customConstraints => [
    "CHECK (entity_kind IN ('entry','bookmark'))",
    'CHECK (revision > 0)',
  ];
}

/// Durable markers protect preparations across process interruption.
@DataClassName('LibraryAssetOperationRow')
class LibraryAssetOperationsTable extends Table {
  /// Asset currently being prepared; it need not be ready yet.
  TextColumn get assetId => text()();

  /// UTC admission time.
  DateTimeColumn get startedAt => dateTime()();

  @override
  String get tableName => 'library_asset_operations';

  @override
  Set<Column<Object>> get primaryKey => {assetId};
}

/// Explicit persistent owners may retain an asset for pending delivery.
@DataClassName('LibraryAssetRetentionRow')
class LibraryAssetRetentionsTable extends Table {
  /// Durable operation/sync owner, without a device path.
  TextColumn get owner => text()();

  /// Retained ready asset.
  TextColumn get assetId => text().references(LibraryAssetsTable, #id)();

  @override
  String get tableName => 'library_asset_retentions';

  @override
  Set<Column<Object>> get primaryKey => {owner, assetId};
}

/// Snapshots are reclaimed only after the last persistent owner releases them.
@DataClassName('LibrarySnapshotRetentionRow')
class LibrarySnapshotRetentionsTable extends Table {
  /// Explicit durable owner.
  TextColumn get owner => text()();

  /// Retained immutable snapshot.
  TextColumn get snapshotId => text().references(LibrarySnapshotsTable, #id)();

  @override
  String get tableName => 'library_snapshot_retentions';

  @override
  Set<Column<Object>> get primaryKey => {owner, snapshotId};
}
