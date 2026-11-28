import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/initialization/model/dependencies.dart';
import 'package:shinga/core/initialization/model/inherited_dependencies.dart';
import 'package:shinga/features/library/application/library_application.dart';
import 'package:shinga/features/library/application/library_assets.dart';
import 'package:shinga/features/library/application/library_bookmarks.dart';
import 'package:shinga/features/library/application/library_edits.dart';
import 'package:shinga/features/library/domain/domain.dart';
import 'package:shinga/features/library/presentation/widgets/library_cover_image.dart';
import 'package:ui_kit/ui_kit.dart';

final class _Assets implements LibraryAssets {
  _Assets(this.resolved);
  final ResolvedCover resolved;
  @override
  Future<ResolvedCover> resolve(String assetId) async => resolved;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _UnavailableAssets implements LibraryAssets {
  final attempts = <Completer<ResolvedCover>>[];
  @override
  Future<ResolvedCover> resolve(String assetId) {
    final attempt = Completer<ResolvedCover>();
    attempts.add(attempt);
    return attempt.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Repository implements LibraryRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Sources implements LibrarySources {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Bookmarks implements LibraryBookmarks {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Edits implements LibraryEdits {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final dimensions in [(600, 600), (900, 600)]) {
    for (final dpr in [1.0, 2.0]) {
      for (final frameHeight in [220.0, 270.0, 330.0]) {
        testWidgets(
          'prepared and saved ${dimensions.$1}x${dimensions.$2} at $dpr DPR, height $frameHeight',
          (
            tester,
          ) async {
            final directory = Directory.systemTemp.createTempSync('cover-parity-');
            addTearDown(() => directory.deleteSync(recursive: true));
            final bytes = image.encodePng(image.Image(width: dimensions.$1, height: dimensions.$2));
            final file = File('${directory.path}/cover')..writeAsBytesSync(bytes);
            final assets = _Assets(ResolvedCover(file, dimensions.$1, dimensions.$2));
            final library = LibraryApplication(
              repository: _Repository(),
              sources: _Sources(),
              bookmarks: _Bookmarks(),
              edits: _Edits(),
              assets: assets,
              disposeLocal: () async {},
            );
            final deps = $MutableDependencies()..library = library;
            final prepared = PreparedCover('id', bytes, dimensions.$1, dimensions.$2);
            Future<int?> show({required bool saved, double? resizedHeight}) async {
              final height = resizedHeight ?? frameHeight;
              await tester.pumpWidget(
                InheritedDependencies(
                  dependencies: deps,
                  child: MaterialApp(
                    home: MediaQuery(
                      data: MediaQueryData(devicePixelRatio: dpr),
                      child: Center(
                        child: SizedBox(
                          width: height * 2 / 3,
                          height: height,
                          child: LibraryCoverImage(
                            cover: saved ? const AssetLibraryCover('id') : null,
                            prepared: saved ? null : prepared,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
              await tester.pump();
              await tester.pump();
              return tester.widget<SaImage>(find.byType(SaImage).first).cacheWidth;
            }

            final memoryWidth = await show(saved: false);
            final memoryImage = tester.state(find.byType(Image).first);
            expect(await show(saved: false, resizedHeight: frameHeight - 20), memoryWidth);
            expect(tester.state(find.byType(Image).first), same(memoryImage));
            final fileWidth = await show(saved: true);
            final fileImage = tester.state(find.byType(Image).first);
            expect(await show(saved: true, resizedHeight: frameHeight - 20), fileWidth);
            expect(tester.state(find.byType(Image).first), same(fileImage));
            final expected = (330 * dimensions.$1 / dimensions.$2 * dpr).ceil().clamp(
              1,
              dimensions.$1,
            );
            expect(memoryWidth, expected);
            expect(fileWidth, memoryWidth);
            await tester.pumpWidget(const SizedBox.shrink());
          },
        );
      }
    }
  }
  testWidgets('prepared cover remains visible under dialog intrinsic layout', (tester) async {
    final bytes = image.encodePng(image.Image(width: 20, height: 20));
    final prepared = PreparedCover('id', bytes, 20, 20);
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: IntrinsicWidth(
            child: SizedBox(
              width: 146,
              height: 219,
              child: LibraryCoverImage(cover: null, prepared: prepared),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byType(SaImage), findsOneWidget);
  });

  testWidgets('prepared cover avoids saved resolution and observes obsolete failures', (
    tester,
  ) async {
    final assets = _UnavailableAssets();
    final library = LibraryApplication(
      repository: _Repository(),
      sources: _Sources(),
      bookmarks: _Bookmarks(),
      edits: _Edits(),
      assets: assets,
      disposeLocal: () async {},
    );
    final deps = $MutableDependencies()..library = library;
    final bytes = image.encodePng(image.Image(width: 20, height: 20));
    final prepared = PreparedCover('new', bytes, 20, 20);
    Future<void> show(PreparedCover? value) async {
      await tester.pumpWidget(
        InheritedDependencies(
          dependencies: deps,
          child: MaterialApp(
            home: Center(
              child: SizedBox(
                width: 180,
                height: 270,
                child: LibraryCoverImage(
                  cover: const AssetLibraryCover('missing'),
                  prepared: value,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    await show(prepared);
    expect(assets.attempts, isEmpty);
    expect(find.byType(SaImage), findsOneWidget);
    await show(null);
    expect(assets.attempts, hasLength(1));
    await show(prepared);
    assets.attempts.first.completeError(const LibraryAssetMissing('missing'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byType(SaImage), findsOneWidget);
    await show(null);
    expect(assets.attempts, hasLength(2));
    assets.attempts.last.completeError(const LibraryAssetMissing('missing'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byType(SaImage), findsOneWidget);
  });
}
