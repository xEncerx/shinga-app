import 'dart:convert';
import 'dart:ffi';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:shinga/features/plugins/domain/domain.dart';

/// An immutable report captured before opening the save dialog.
final class PluginLogReport {
  /// Captures metadata and retained entries synchronously.
  PluginLogReport(InstalledPlugin plugin, PluginLogView view)
    : _captured = {
        'schemaVersion': 1,
        'reportTime': DateTime.now().toUtc().toIso8601String(),
        'plugin': {
          'reference': {
            'pluginId': plugin.reference.pluginId,
            'installationId': plugin.reference.installationId,
          },
          'version': plugin.manifest.version.toString(),
          'digest': plugin.digest,
          'origin': plugin.origin.name,
          'signer': plugin.signer.name,
          'enabled': plugin.enabled,
          'readiness': plugin.readiness.name,
          'grantedHosts': [for (final host in plugin.grantedHosts) host.toString()],
          'manifestVersion': plugin.manifest.manifestVersion.toString(),
          'pluginApiVersion': plugin.manifest.pluginApiVersion.toString(),
        },
        'retention': {
          'maxEntries': 256,
          'maxBytes': 1048576,
          'globalMaxBytes': 8388608,
          'droppedCount': view.droppedCount,
        },
        'entries': [
          for (final entry in view.entries)
            {
              'pluginId': entry.pluginId,
              'version': entry.version,
              'invocationId': entry.invocationId,
              'callId': entry.callId,
              'time': entry.time.toUtc().toIso8601String(),
              'level': entry.level,
              'message': entry.message,
              'details': entry.details,
            },
        ],
      };

  final Map<String, Object?> _captured;

  /// Adds installed application and device metadata to the captured report.
  Future<Uint8List> encode() async {
    final package = await PackageInfo.fromPlatform();
    final device = DeviceInfoPlugin();
    final Map<String, Object?> platform;
    if (defaultTargetPlatform == TargetPlatform.android) {
      final info = await device.androidInfo;
      platform = {
        'os': 'android',
        'version': info.version.release,
        'model': info.model,
        'processAbi': Abi.current().toString(),
      };
    } else if (defaultTargetPlatform == TargetPlatform.windows) {
      final info = await device.windowsInfo;
      platform = {
        'os': 'windows',
        'version': info.displayVersion,
        'model': null,
        'processAbi': Abi.current().toString(),
      };
    } else {
      throw UnsupportedError('Unsupported platform');
    }
    return Uint8List.fromList(
      utf8.encode(
        const JsonEncoder.withIndent('  ').convert({
          ..._captured,
          'app': {'version': package.version, 'build': package.buildNumber},
          'device': platform,
        }),
      ),
    );
  }
}
