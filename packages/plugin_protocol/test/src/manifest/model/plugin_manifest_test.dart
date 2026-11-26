import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:test/test.dart';

void main() {
  group('PluginManifest', () {
    test('stores normalized values without parsing behavior', () {
      final manifest = PluginManifest(
        manifestVersion: ManifestFormatVersion.tryParse(1)!,
        id: PluginId.tryParse('dev.shinga.source')!,
        name: 'Source',
        version: PluginVersion.tryParse('1.2.3')!,
        pluginApiVersion: PluginApiVersion.tryParse('>=1.0.0 <2.0.0')!,
        entry: PluginEntryPath.tryParse('dist/index.dart')!,
        icon: 'https://example.com/icon.png',
        permissions: const PluginPermissions(),
        settings: const [],
      );

      expect(manifest.manifestVersion.value, 1);
      expect(manifest.id.value, 'dev.shinga.source');
      expect(manifest.name, 'Source');
      expect(manifest.version.value, '1.2.3');
      expect(manifest.pluginApiVersion.value, '>=1.0.0 <2.0.0');
      expect(manifest.entry.value, 'dist/index.dart');
      expect(manifest.icon, 'https://example.com/icon.png');
      expect(manifest.permissions.network, isNull);
      expect(manifest.settings, isEmpty);
    });

    test('keeps an immutable defensive copy of settings', () {
      final settings = <PluginSettingDefinition>[
        TextPluginSettingDefinition(
          id: 'language',
          label: LocalizedText({LocaleTag.tryParse('en')!: 'Language'}),
          required: false,
          defaultValue: 'en',
        ),
      ];
      final manifest = PluginManifest(
        manifestVersion: ManifestFormatVersion.tryParse(1)!,
        id: PluginId.tryParse('dev.shinga.source')!,
        name: 'Source',
        version: PluginVersion.tryParse('1.0.0')!,
        pluginApiVersion: PluginApiVersion.tryParse('>=1.0.0 <2.0.0')!,
        entry: PluginEntryPath.tryParse('index.dart')!,
        permissions: const PluginPermissions(),
        settings: settings,
      );

      settings.clear();

      expect(manifest.settings, hasLength(1));
      expect(manifest.settings.clear, throwsUnsupportedError);
      expect(manifest.icon, isNull);
    });

    test('rejects a blank name from direct construction', () {
      expect(
        () => _manifest(name: '  '),
        throwsArgumentError,
      );
    });

    test('rejects duplicate setting identifiers from direct construction', () {
      final label = LocalizedText({LocaleTag.tryParse('en')!: 'Label'});
      final duplicateSettings = [
        TextPluginSettingDefinition(
          id: 'language',
          label: label,
          required: false,
          defaultValue: null,
        ),
        TextPluginSettingDefinition(
          id: 'language',
          label: label,
          required: false,
          defaultValue: null,
        ),
      ];

      expect(
        () => PluginManifest(
          manifestVersion: ManifestFormatVersion.tryParse(1)!,
          id: PluginId.tryParse('dev.shinga.source')!,
          name: 'Source',
          version: PluginVersion.tryParse('1.0.0')!,
          pluginApiVersion: PluginApiVersion.tryParse('>=1.0.0 <2.0.0')!,
          entry: PluginEntryPath.tryParse('index.dart')!,
          permissions: const PluginPermissions(),
          settings: duplicateSettings,
        ),
        throwsArgumentError,
      );
    });

    test('accepts the independently authored V1 icon extension corpus', () {
      const acceptedIcons = [
        'https://cdn.example.com/icon.apng',
        'https://cdn.example.com/icon.avif',
        'https://cdn.example.com/icon.bmp',
        'https://cdn.example.com/icon.gif',
        'https://cdn.example.com/icon.ico',
        'https://cdn.example.com/icon.jpeg',
        'https://cdn.example.com/icon.jpg',
        'https://cdn.example.com/icon.png?size=128#preview',
        'https://cdn.example.com/icon.svg',
        'https://cdn.example.com/icon.svgz',
        'https://cdn.example.com/icon.tif',
        'https://cdn.example.com/icon.tiff',
        'https://cdn.example.com/icon.webp',
      ];

      for (final icon in acceptedIcons) {
        expect(_manifest(icon: icon).icon, icon, reason: icon);
      }
    });

    test('rejects the independently authored invalid V1 icon path corpus', () {
      const invalidIcons = [
        'images/icon.png',
        'ftp://cdn.example.com/icon.png',
        'https:///icon.png',
        'https://[invalid/icon.png',
        'https://cdn.example.com/icon',
        'https://cdn.example.com/icon.txt',
        'https://cdn.example.com/icon.png.exe',
      ];

      for (final icon in invalidIcons) {
        expect(() => _manifest(icon: icon), throwsArgumentError, reason: icon);
      }
    });
  });
}

PluginManifest _manifest({String name = 'Source', String? icon}) {
  return PluginManifest(
    manifestVersion: ManifestFormatVersion.tryParse(1)!,
    id: PluginId.tryParse('dev.shinga.source')!,
    name: name,
    version: PluginVersion.tryParse('1.0.0')!,
    pluginApiVersion: PluginApiVersion.tryParse('>=1.0.0 <2.0.0')!,
    entry: PluginEntryPath.tryParse('index.dart')!,
    icon: icon,
    permissions: const PluginPermissions(),
    settings: const [],
  );
}
