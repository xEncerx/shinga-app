import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Saves through the platform's native document picker.
Future<bool> savePluginLogReport(Uint8List bytes) async {
  const name = 'plugin-logs.json';
  if (defaultTargetPlatform == TargetPlatform.android) {
    return await const MethodChannel('shinga/plugin_log_export').invokeMethod<bool>(
          'save',
          {'name': name, 'bytes': bytes},
        ) ??
        false;
  }
  if (defaultTargetPlatform == TargetPlatform.windows) {
    final location = await getSaveLocation(
      suggestedName: name,
      acceptedTypeGroups: const [
        XTypeGroup(label: 'JSON', extensions: ['json']),
      ],
    );
    if (location == null) return false;
    await XFile.fromData(bytes, mimeType: 'application/json').saveTo(location.path);
    return true;
  }
  throw UnsupportedError('Unsupported platform');
}
