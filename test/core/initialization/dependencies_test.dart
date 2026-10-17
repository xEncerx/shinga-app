import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shinga/core/initialization/model/dependencies.dart';

/// Exercises public dependency disposal through asynchronous resource settlement.
void main() {
  for (final fails in [false, true]) {
    test('dependency disposal shares ${fails ? 'failed' : 'successful'} settlement', () async {
      final mutable = $MutableDependencies();
      final Dependencies dependencies = mutable;
      final entered = Completer<void>();
      final release = Completer<void>();
      addTearDown(() {
        if (!release.isCompleted) release.complete();
      });
      final failure = StateError('resource close failed');
      final calls = <String>[];
      mutable
        ..addDisposer(() => calls.add('last'))
        ..addDisposer(() async {
          calls.add('held');
          entered.complete();
          await release.future;
        })
        ..addDisposer(() {
          calls.add('first');
          if (fails) throw failure;
        });
      final first = dependencies.dispose();
      final second = dependencies.dispose();
      expect(identical(first, second), isTrue);
      var settled = false;
      final observed = Future.wait(
        [first, second].map((future) async {
          try {
            await future;
            expect(fails, isFalse);
          } on Object catch (error) {
            expect(fails, isTrue);
            expect(error, same(failure));
          }
        }),
      ).then((_) => settled = true);
      await entered.future.timeout(const Duration(seconds: 5));
      expect(settled, isFalse);
      expect(calls, ['first', 'held']);
      expect(() => mutable.addDisposer(() {}), throwsStateError);
      release.complete();
      await observed.timeout(const Duration(seconds: 5));
      expect(calls, ['first', 'held', 'last']);
      expect(identical(dependencies.dispose(), first), isTrue);
    });
  }
}
