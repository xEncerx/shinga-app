import 'dart:convert';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:plugin_host_persistence/src/plugin_log_store.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/features/plugins/domain/domain.dart';
import 'package:shinga/features/plugins/presentation/infrastructure/plugin_log_report.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows) DeviceInfoPlusWindowsPlugin.registerWith();
  test('export freezes full redacted entries and excludes unrelated manifest data', () async {
    if (Platform.isWindows) {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
    }
    PackageInfo.setMockInitialValues(
      appName: 'app',
      packageName: 'package',
      version: '1.2.3',
      buildNumber: '7',
      buildSignature: '',
    );
    final manifest = const PluginManifestParser()
        .parse(
          jsonEncode({
            'manifestVersion': 1,
            'id': 'dev.example.logs',
            'name': 'private fixture name',
            'version': '1.0.0',
            'pluginApiVersion': '>=1.0.0 <2.0.0',
            'entry': 'index.dart',
            'settings': [
              {
                'id': 'private-setting',
                'type': 'secret',
                'label': {'en': 'Private'},
              },
            ],
          }),
        )
        .manifest!;
    final plugin = InstalledPlugin(
      reference: const SourceReference(pluginId: 'dev.example.logs', installationId: 'one'),
      manifest: manifest,
      digest: 'digest',
      origin: PluginOrigin.localProject,
      signer: PluginSignerStatus.unsigned,
      signerKey: null,
      enabled: true,
      readiness: PluginReadiness.ready,
      grantedHosts: const [],
    );
    final store = PluginLogStore();
    addTearDown(store.dispose);
    store
      ..retainSecrets('one', ['secret-value'])
      ..add(
        'one',
        'dev.example.logs',
        '1',
        'call',
        PluginHostLog.tryCreate(
          level: PluginHostLogLevel.info,
          message: 'secret-value',
          details: {'nested': 'secret-value'},
        )!,
      );
    final report = PluginLogReport(plugin, store.read('one'));
    store.clear('one');
    final json = utf8.decode(await report.encode());
    expect(json, contains('[REDACTED]'));
    expect(json, contains('nested'));
    expect(json, isNot(contains('secret-value')));
    expect(json, isNot(contains('private-setting')));
    expect(json, isNot(contains('private fixture name')));
    final decoded = jsonDecode(json) as Map<String, dynamic>;
    expect(
      decoded.keys,
      containsAll([
        'schemaVersion',
        'reportTime',
        'plugin',
        'retention',
        'entries',
        'app',
        'device',
      ]),
    );
    expect(decoded['entries'], hasLength(1));
    expect(decoded['app'], {'version': '1.2.3', 'build': '7'});
    expect((decoded['plugin'] as Map)['digest'], 'digest');
    expect((decoded['retention'] as Map)['maxEntries'], 256);
    final device = decoded['device'] as Map;
    expect(device.keys.toSet(), {'os', 'version', 'model', 'processAbi'});
    if (Platform.isWindows) {
      expect(device['os'], 'windows');
      expect(device['model'], isNull);
    }
    final empty =
        jsonDecode(utf8.decode(await PluginLogReport(plugin, store.read('one')).encode())) as Map;
    expect(empty['entries'], isEmpty);
  });
}
