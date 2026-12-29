import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// Clipboard interaction shared by buttons and menu commands.
abstract final class SaClipboard {
  /// Resolves the current payload once and returns whether the write succeeded.
  /// Feedback is local to the still-visible initiating route.
  static Future<bool> copy({
    required BuildContext context,
    required ValueGetter<String> getTextToCopy,
    required String copyFailedMessage,
    String? copiedMessage,
  }) async {
    final route = ModalRoute.of(context);
    try {
      await Clipboard.setData(ClipboardData(text: getTextToCopy()));
    } on Object catch (error) {
      // Lazy JSON formatting and stale selection can also fail with Errors.
      if (error is! Exception &&
          error is! StateError &&
          error is! ArgumentError &&
          error is! UnsupportedError) {
        rethrow;
      }
      if (context.mounted && (route == null || route.isCurrent)) {
        ScaffoldMessengerHelper.showError(context: context, title: copyFailedMessage);
      }
      return false;
    }
    if (copiedMessage != null &&
        !kIsWeb &&
        context.mounted &&
        (route == null || route.isCurrent) &&
        switch (defaultTargetPlatform) {
          TargetPlatform.windows || TargetPlatform.macOS || TargetPlatform.linux => true,
          TargetPlatform.android || TargetPlatform.iOS || TargetPlatform.fuchsia => false,
        }) {
      ScaffoldMessengerHelper.showMessage(context: context, title: copiedMessage);
    }
    return true;
  }
}
