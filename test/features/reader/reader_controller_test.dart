import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shinga/features/reader/presentation/state/reader_controller.dart';
import 'package:webview_guardian/webview_guardian.dart';

class _Browser implements WebViewController {
  final List<Completer<bool>> back = [];
  final List<Completer<bool>> forward = [];

  @override
  Future<bool> canGoBack() {
    final result = Completer<bool>();
    back.add(result);
    return result.future;
  }

  @override
  Future<bool> canGoForward() {
    final result = Completer<bool>();
    forward.add(result);
    return result.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('older navigation results cannot replace a newer browser state', () async {
    final controller = ReaderController();
    final browser = _Browser();
    controller.attach(browser);
    final old = controller.updateNavigation();
    final latest = controller.updateNavigation();
    browser.back[1].complete(true);
    browser.forward[1].complete(true);
    await latest;
    browser.back[0].complete(false);
    browser.forward[0].complete(false);
    await old;
    expect(controller.state.canGoBack, isTrue);
    expect(controller.state.canGoForward, isTrue);
    await controller.close();
  });

  test('both navigation failures are observed even after closure', () async {
    final controller = ReaderController();
    final browser = _Browser();
    final reports = <FlutterErrorDetails>[];
    final previous = FlutterError.onError;
    FlutterError.onError = reports.add;
    try {
      controller.attach(browser);
      final update = controller.updateNavigation();
      await controller.close();
      browser.forward.single.completeError(StateError('forward'));
      browser.back.single.completeError(StateError('back'));
      await update;
      expect(reports, hasLength(1));
      expect(reports.single.exception, isA<StateError>());
    } finally {
      FlutterError.onError = previous;
    }
  });
}
