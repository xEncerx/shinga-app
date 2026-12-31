import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_protocol/plugin_values.dart' show LocaleTag;
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/features/library/data/library_image_files.dart';
import 'package:shinga/features/library/library.dart';
import 'package:shinga/features/library/presentation/metadata_editor/state/metadata_editor/metadata_draft.dart';
import 'package:shinga/features/library/presentation/metadata_editor/state/state.dart';
import 'package:shinga/features/plugins/domain/source_models.dart';
import 'package:shinga/features/title_detail/presentation/state/title_detail_controller.dart';
import 'package:shinga/features/titles/titles.dart';

final class _Offline implements LibrarySources {
  @override
  Future<SourceResult<CatalogTitleDetails>> fetch(
    SourceKey key, {
    PluginCancellationToken? cancellation,
  }) async => throw StateError('Unexpected provider fetch');
  @override
  Future<SourceResult<Uri>> readUrl(SourceKey key, PluginCancellationToken cancellation) async =>
      throw StateError('Unexpected provider URL lookup');
}

void main() {
  const dates = PublicationDates('ru');
  test('calendar input rejects rollover, ambiguous formats and year zero', () {
    const us = PublicationDates('en');
    final leap = DateTime.utc(2024, 2, 29);
    expect(dates.parse('29.02.2024'), leap);
    expect(us.parse('02/29/2024'), leap);
    expect(dates.format(DateTime(2024, 2, 29)), '29.02.2024');
    for (final invalid in ['29.02.2023', '31.04.2024', '01.01.0000', '01/02/2025', '01.00.2025']) {
      expect(dates.parse(invalid), isNull);
    }
    expect(us.parse('29/02/2024'), isNull);
    final original = MetadataDraft.start(
      MetadataField.publicationEnd,
      leap,
      inherited: true,
      dates: dates,
    );
    expect(original.change('31.04.2024').invalid, isTrue);
    expect(original.change('31.03.2024').edit!.value, DateTime.utc(2024, 3, 31));
  });

  test('restoring equal text changes intent, undo retains a previous override', () {
    final draft = MetadataDraft.start(MetadataField.title, 'Local', inherited: false, dates: dates);
    final restored = draft.restore('Local');
    expect(restored.edit!.isInherited, isTrue);
    expect(restored.change(' ').invalid, isTrue);
    final undo = restored.change('Replacement').undo();
    expect(undo.value, 'Local');
    expect(undo.dirty, isFalse);
    expect(undo.canRestore, isTrue);
    expect(restored.committed().canRestore, isFalse);
  });

  test('chip edits preserve commas and order; duplicate names and bad counts stay invalid', () {
    final draft = MetadataDraft.start(MetadataField.authors, null, inherited: true, dates: dates);
    final edited = draft.change(['Last, First', 'Second']);
    expect(edited.edit!.value, ['Last, First', 'Second']);
    expect(edited.change(['Second', 'Second']).invalid, isTrue);
    expect(edited.change(<String>[]).dirty, isFalse);
    final count = MetadataDraft.start(MetadataField.chapterCount, 3, inherited: true, dates: dates);
    for (final text in ['-1', '0x10', '1.2', '9007199254740992']) {
      expect(count.change(text).invalid, isTrue);
    }
    expect(count.change('0').edit!.value, 0);
    expect(count.change('').edit!.value, isNull);
  });

  group('membership-bound local edits', () {
    late LibraryApplication library;
    late EntryTarget target;
    late Directory directory;
    late Snapshot snapshot;
    setUp(() async {
      directory = await Directory.systemTemp.createTemp('title-edits-');
      library = await LibraryApplication.open(directory, _Offline(), const LibraryImageFiles());
      final key = SourceKey('org.example.library', 'series');
      snapshot = Snapshot(
        key: key,
        fetchedAt: DateTime.utc(2024),
        locale: 'en',
        pluginDigest: 'a' * 64,
        title: const {'en': 'Source'},
        description: const {'en': 'Source description'},
      );
      target = await library.store.add(
        key,
        snapshot,
        (await library.store.bookmarkSelection()).order.first,
      );
    });
    tearDown(() async {
      await library.dispose();
      await directory.delete(recursive: true);
    });

    test(
      'restore all stages inherited values, including clear, while undo cancels only one field',
      () async {
        await library.store.metadata(target, [
          MetadataField.title.replace('Custom'),
          MetadataField.description.clear(),
        ]);
        final owner = MetadataEditorCubit(
          library,
          target.id.value,
          LocaleTag.tryParse('en')!,
          opened: target,
        );
        try {
          await owner.stream.firstWhere((state) => state.loaded);
          owner.restore();
          expect(owner.state.fields[MetadataField.description]!.value, 'Source description');
          owner
            ..change(MetadataField.title, 'Edited')
            ..undo(MetadataField.title);
          expect(owner.state.fields[MetadataField.title]!.value, 'Custom');
          expect(
            (await library.store.watchEntry(target.id).first)!.metadata.value(
              MetadataField.description,
              'en',
            ),
            isNull,
          );
          expect(await owner.save(), isTrue);
          final saved = (await library.store.watchEntry(target.id).first)!.metadata;
          expect(saved.override(MetadataField.description).isInherited, isTrue);
          expect(saved.value(MetadataField.title, 'en'), 'Custom');
        } finally {
          await owner.close();
        }
      },
    );

    test(
      'restore follows concurrent replacement and clear while undo keeps opening text',
      () async {
        final owner = MetadataEditorCubit(library, target.id.value, LocaleTag.tryParse('en')!);
        addTearDown(owner.close);
        await owner.stream.firstWhere((state) => state.loaded);
        expect(owner.state.canRestore, isFalse);
        final observed = owner.stream.firstWhere(
          (state) => state.entry!.metadata.value(MetadataField.title, 'en') == 'Synced',
        );
        await library.store.metadata(target, [
          MetadataField.title.replace('Synced'),
          MetadataField.description.clear(),
        ]);
        await observed;
        expect(owner.state.canRestore, isTrue);
        owner
          ..change(MetadataField.title, 'Local')
          ..restore(MetadataField.title);
        expect(owner.state.fields[MetadataField.title]!.edit!.isInherited, isTrue);
        owner.undo(MetadataField.title);
        expect(owner.state.fields[MetadataField.title]!.value, 'Source');
        expect(owner.state.dirty, isFalse);
        owner.restore();
        expect(owner.state.canRestore, isFalse);
        expect(await owner.save(), isTrue);
        final saved = (await library.store.watchEntry(target.id).first)!.metadata;
        expect(saved.override(MetadataField.title).isInherited, isTrue);
        expect(saved.override(MetadataField.description).isInherited, isTrue);
        expect(saved.value(MetadataField.description, 'en'), 'Source description');
      },
    );

    test(
      'reader delta preserves intervening marker sync and rejects URL ABA for the whole edit',
      () async {
        const url = 'https://example.org/a';
        final store = library.store;
        await store.editProgress(target, chapter: ' 1b ', volume: 'II', url: (value: url));
        final owner = TitleDetailCubit(library: library);
        try {
          await owner.load(TitleDetailTarget.saved(target.id.value));
          final opened = owner.state.data!.entry!.userState.progress;
          await store.editProgress(target, volume: 'III');
          final delta = ProgressDelta(
            opened,
            chapter: '',
            volume: 'II',
            url: 'https://example.org/b',
          );
          await owner.submitProgress(Object(), target, delta, opened: opened);
          final updated = (await store.watchEntry(target.id).first)!.userState.progress;
          expect(
            (updated.chapter, updated.volume, updated.url),
            ('', 'III', 'https://example.org/b'),
          );
          await store.editProgress(target, url: (value: url));
          await owner.submitProgress(
            Object(),
            target,
            ProgressDelta(opened, chapter: 'new', volume: 'II', url: ''),
            opened: opened,
          );
          expect(owner.state.mutation, isA<TitleMutation$Failure>());
          final after = (await store.watchEntry(target.id).first)!.userState.progress;
          expect((after.chapter, after.volume, after.url), ('', 'III', url));
          final clear = ProgressDelta(after, chapter: ' 1b ', volume: 'III', url: '');
          await owner.submitProgress(Object(), target, clear);
          final manual = (await store.watchEntry(target.id).first)!.userState.progress;
          expect((manual.chapter, manual.volume, manual.url), (' 1b ', 'III', null));
        } finally {
          await owner.close();
        }
      },
    );
  });
}
