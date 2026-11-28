part of 'package:shinga/core/storage/app_database.dart';

void _setupLibraryFunctions(CommonDatabase database) {
  database
    ..createFunction(
      functionName: 'library_lower',
      deterministic: true,
      function: (arguments) => (arguments.single as String?)?.toLowerCase(),
    )
    ..createFunction(
      functionName: 'library_title',
      deterministic: true,
      function: (arguments) {
        final json = arguments[0] as String?;
        if (json == null) return null;
        final value = jsonDecode(json);
        if (value is String) return value;
        final values = (value as Map).cast<String, String>();
        return LocalizedText({
          for (final entry in values.entries) LocaleTag.tryParse(entry.key)!: entry.value,
        }).resolve(LocaleTag.tryParse(arguments[1]! as String)!);
      },
    );
}

Future<void> _seedLibrary(AppDatabase database) async {
  final now = DateTime.now().toUtc();
  await database.batch(
    (batch) => batch.insertAll(database.libraryBookmarksTable, [
      for (final builtin in BuiltinBookmark.values)
        LibraryBookmarksTableCompanion.insert(
          id: builtin.id,
          builtinKey: Value(LibraryBookmarkKeys.builtin(builtin)),
          argb: builtin.initialArgb,
          iconKey: LibraryBookmarkKeys.icon(builtin.initialIcon),
          sortOrder: builtin.index,
          revision: 1,
          createdAt: now,
          updatedAt: now,
        ),
    ]),
  );
}
