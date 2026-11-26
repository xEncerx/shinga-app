import 'dart:convert';

import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:test/test.dart';

void main() {
  group('PluginManifestParser JSON handling', () {
    test('parses a valid version 1 manifest', () {
      final manifest = _minimalManifest()
        ..['icon'] = 'https://cdn.example.com/source.SVG?version=1#icon';

      final result = const PluginManifestParser().parse(jsonEncode(manifest));

      expect(result.isSuccess, isTrue);
      expect(result.hasErrors, isFalse);
      expect(result.manifest?.id.value, 'dev.shinga.source');
      expect(result.manifest?.entry.value, 'index.dart');
      expect(result.manifest?.icon, 'https://cdn.example.com/source.SVG?version=1#icon');
      expect(result.diagnostics, isEmpty);
    });

    test('invalidates the full manifest for an invalid icon', () {
      final manifest = _minimalManifest()..['icon'] = 'https://example.com/icon.json';

      final result = const PluginManifestParser().parse(jsonEncode(manifest));

      expect(result.isSuccess, isFalse);
      expect(result.manifest, isNull);
      expect(result.diagnostics.single.code, 'manifest.icon.invalid');
      expect(result.diagnostics.single.path.toString(), r'$.icon');
    });

    test('matches the independently authored V1 icon conformance corpus', () {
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
      const invalidIcons = [
        'images/icon.png',
        'ftp://cdn.example.com/icon.png',
        'https:///icon.png',
        'https://[invalid/icon.png',
        'https://cdn.example.com/icon',
        'https://cdn.example.com/icon.txt',
        'https://cdn.example.com/icon.png.exe',
      ];

      for (final icon in acceptedIcons) {
        final result = const PluginManifestParser().parse(
          jsonEncode(_minimalManifest()..['icon'] = icon),
        );

        expect(result.isSuccess, isTrue, reason: icon);
        expect(result.manifest?.icon, icon, reason: icon);
      }
      for (final icon in invalidIcons) {
        final result = const PluginManifestParser().parse(
          jsonEncode(_minimalManifest()..['icon'] = icon),
        );

        expect(result.isSuccess, isFalse, reason: icon);
        expect(result.diagnostics.single.code, 'manifest.icon.invalid', reason: icon);
      }
    });

    test('reports malformed JSON without throwing', () {
      final result = const PluginManifestParser().parse('{"manifestVersion": 1');

      expect(result.isSuccess, isFalse);
      expect(result.manifest, isNull);
      expect(result.diagnostics.single.code, 'manifest.json.invalid');
      expect(result.diagnostics.single.path.toString(), r'$');
    });

    test('requires an object at the document root', () {
      for (final source in ['[]', 'null', '"manifest"']) {
        final result = const PluginManifestParser().parse(source);

        expect(result.manifest, isNull, reason: source);
        expect(result.diagnostics.single.code, 'manifest.field.type_mismatch', reason: source);
        expect(result.diagnostics.single.path.toString(), r'$', reason: source);
      }
    });
  });

  group('PluginManifestParser version dispatch', () {
    test('reports a missing manifest version', () {
      final result = const PluginManifestParser().parse('{}');

      expect(result.manifest, isNull);
      expect(result.diagnostics.single.code, 'manifest.field.missing');
      expect(result.diagnostics.single.path.toString(), r'$.manifestVersion');
    });

    test('reports a non-integer manifest version', () {
      final result = const PluginManifestParser().parse('{"manifestVersion":"1"}');

      expect(result.manifest, isNull);
      expect(result.diagnostics.single.code, 'manifest.field.type_mismatch');
      expect(result.diagnostics.single.path.toString(), r'$.manifestVersion');
    });

    test('rejects non-positive manifest versions', () {
      final result = const PluginManifestParser().parse('{"manifestVersion":0}');

      expect(result.manifest, isNull);
      expect(result.diagnostics.single.code, 'manifest.version.invalid');
    });

    test('does not dispatch unsupported manifest versions', () {
      final result = const PluginManifestParser().parse('{"manifestVersion":2}');

      expect(result.manifest, isNull);
      expect(result.diagnostics, hasLength(1));
      expect(result.diagnostics.single.code, 'manifest.version.unsupported');
      expect(result.diagnostics.single.path.toString(), r'$.manifestVersion');
    });
  });

  group('PluginManifestParser result', () {
    test('rejects unknown fields throughout retained manifest shapes', () {
      final cases = <({Map<String, Object?> manifest, String path})>[
        (
          manifest: _minimalManifest()..['futureField'] = true,
          path: r'$.futureField',
        ),
        (
          manifest: _minimalManifest()..['permissions'] = <String, Object?>{'filesystem': true},
          path: r'$.permissions.filesystem',
        ),
        (
          manifest: _minimalManifest()
            ..['permissions'] = <String, Object?>{
              'network': <String, Object?>{
                'hosts': <Object?>['api.example.com'],
                'timeout': 30,
              },
            },
          path: r'$.permissions.network.timeout',
        ),
        (
          manifest: _minimalManifest()
            ..['settings'] = <Object?>[
              <String, Object?>{
                'id': 'query',
                'type': 'text',
                'label': <String, Object?>{'en': 'Query'},
                'unexpected': true,
              },
            ],
          path: r'$.settings[0].unexpected',
        ),
        (
          manifest: _minimalManifest()
            ..['settings'] = <Object?>[
              <String, Object?>{
                'id': 'language',
                'type': 'select',
                'label': <String, Object?>{'en': 'Language'},
                'options': <Object?>[
                  <String, Object?>{
                    'value': 'en',
                    'label': <String, Object?>{'en': 'English'},
                    'unexpected': true,
                  },
                ],
              },
            ],
          path: r'$.settings[0].options[0].unexpected',
        ),
      ];

      for (final testCase in cases) {
        final result = const PluginManifestParser().parse(jsonEncode(testCase.manifest));

        expect(result.isSuccess, isFalse, reason: testCase.path);
        expect(result.manifest, isNull, reason: testCase.path);
        expect(result.diagnostics, hasLength(1), reason: testCase.path);
        expect(result.diagnostics.single.severity, DiagnosticSeverity.error);
        expect(result.diagnostics.single.path.toString(), testCase.path);
      }
    });

    test('does not perform API compatibility checks', () {
      final manifest = _minimalManifest()..['pluginApiVersion'] = '>=2.0.0 <3.0.0';

      final result = const PluginManifestParser().parse(jsonEncode(manifest));

      expect(result.isSuccess, isTrue);
      expect(result.manifest?.pluginApiVersion.value, '>=2.0.0 <3.0.0');
    });

    test('rejects legacy integers and malformed requirements', () {
      for (final requirement in [1, '>=', '']) {
        final manifest = _minimalManifest()..['pluginApiVersion'] = requirement;
        final result = const PluginManifestParser().parse(jsonEncode(manifest));
        expect(result.isSuccess, isFalse, reason: '$requirement');
        expect(result.manifest, isNull);
      }
    });

    test('exposes immutable diagnostics', () {
      final result = const PluginManifestParser().parse('{}');

      expect(result.diagnostics.clear, throwsUnsupportedError);
    });

    test('preserves setting descriptions through the complete parser', () {
      const source = '**Needed** for remote authentication.\n';
      final manifest = _minimalManifest()
        ..['settings'] = <Object?>[
          <String, Object?>{
            'id': 'token',
            'type': 'secret',
            'label': <String, Object?>{'en': 'Token'},
            'description': <String, Object?>{'EN': source},
          },
        ];

      final result = const PluginManifestParser().parse(jsonEncode(manifest));

      expect(result.isSuccess, isTrue);
      expect(
        result.manifest?.settings.single.description?.values[LocaleTag.tryParse('en')],
        source,
      );
      expect(result.diagnostics, isEmpty);
    });

    test('accepts exactly 4000 multi-code-unit description graphemes', () {
      const combiningSequence = 'e\u0301';
      const familyEmoji = '\u{1F468}\u200D\u{1F469}\u200D\u{1F467}\u200D\u{1F466}';
      final source = '${combiningSequence * 2000}${familyEmoji * 2000}';
      final manifest = _minimalManifest()
        ..['settings'] = <Object?>[
          <String, Object?>{
            'id': 'summary',
            'type': 'text',
            'label': <String, Object?>{'en': 'Summary'},
            'description': <String, Object?>{'en': source},
          },
        ];

      final result = const PluginManifestParser().parse(jsonEncode(manifest));

      expect(result.isSuccess, isTrue);
      expect(result.manifest?.settings.single.description?.values.values.single, source);
    });

    test('invalidates the full manifest for an over-limit setting description', () {
      const familyEmoji = '\u{1F468}\u200D\u{1F469}\u200D\u{1F467}\u200D\u{1F466}';
      final manifest = _minimalManifest()
        ..['settings'] = <Object?>[
          <String, Object?>{
            'id': 'token',
            'type': 'secret',
            'label': <String, Object?>{'en': 'Token'},
            'description': <String, Object?>{'EN': familyEmoji * 4001},
          },
        ];

      final result = const PluginManifestParser().parse(jsonEncode(manifest));

      expect(result.isSuccess, isFalse);
      expect(result.manifest, isNull);
      expect(result.diagnostics.single.code, 'manifest.setting.description.too_long');
      expect(
        result.diagnostics.single.path.toString(),
        r'$.settings[0].description.EN',
      );
      expect(
        result.diagnostics.single.message,
        'Setting description must not exceed 4000 characters.',
      );
    });

    test('rejects duplicate normalized network hosts through the public parser', () {
      final manifest = _minimalManifest()
        ..['permissions'] = <String, Object?>{
          'network': <String, Object?>{
            'hosts': <Object?>['API.Example.COM', 'api.example.com'],
          },
        };

      final result = const PluginManifestParser().parse(jsonEncode(manifest));

      expect(result.isSuccess, isFalse);
      expect(result.manifest, isNull);
      expect(result.diagnostics.single.code, 'manifest.permissions.network.host.duplicate');
      expect(result.diagnostics.single.path.toString(), r'$.permissions.network.hosts[1]');
    });

    test('preserves common, option-shape, duplicate, and default failure order', () {
      final manifest = _minimalManifest()
        ..['settings'] = [
          {
            'id': ' ',
            'label': 27,
            'description': {'EN': 'a' * 4001},
            'required': 'yes',
            'type': 'multiSelect',
            'options': [
              {'value': ' ', 'label': 27, 'extra': true},
              {
                'value': 'red',
                'label': {'en': 'First'},
              },
              {
                'value': 'red',
                'label': {'en': 'Second'},
              },
              {
                'value': 34,
                'label': {'en': 'Third'},
              },
            ],
            'defaultValue': ['unknown', 7, 'unknown', 'red', 'red'],
            'future': true,
          },
        ];
      final result = const PluginManifestParser().parse(jsonEncode(manifest));
      expect(result.isSuccess, isFalse);
      expect(result.manifest, isNull);
      expect(
        result.diagnostics.map((diagnostic) => (diagnostic.code, diagnostic.path.toString())),
        [
          ('manifest.setting.id.empty', r'$.settings[0].id'),
          ('manifest.field.type_mismatch', r'$.settings[0].label'),
          ('manifest.setting.description.too_long', r'$.settings[0].description.EN'),
          ('manifest.field.type_mismatch', r'$.settings[0].required'),
          ('manifest.setting.option.value.empty', r'$.settings[0].options[0].value'),
          ('manifest.field.type_mismatch', r'$.settings[0].options[0].label'),
          ('manifest.field.unknown', r'$.settings[0].options[0].extra'),
          ('manifest.field.type_mismatch', r'$.settings[0].options[3].value'),
          ('manifest.setting.option.value.duplicate', r'$.settings[0].options[2].value'),
          ('manifest.setting.default.not_in_options', r'$.settings[0].defaultValue[0]'),
          ('manifest.field.type_mismatch', r'$.settings[0].defaultValue[1]'),
          ('manifest.setting.default.not_in_options', r'$.settings[0].defaultValue[2]'),
          ('manifest.setting.default.duplicate', r'$.settings[0].defaultValue[2]'),
          ('manifest.setting.default.duplicate', r'$.settings[0].defaultValue[4]'),
          ('manifest.field.unknown', r'$.settings[0].future'),
        ],
      );
      expect(
        result.diagnostics.every((diagnostic) => diagnostic.severity == DiagnosticSeverity.error),
        isTrue,
      );
    });

    test('malformed or missing choices still precede undeclared defaults', () {
      for (final options in <Object?>[null, 1, <Object?>[]]) {
        final setting = <String, Object?>{
          'id': 'select',
          'label': {'en': 'Select'},
          'type': 'select',
          'options': ?options,
          'defaultValue': 'unknown',
        };
        final result = const PluginManifestParser().parse(
          jsonEncode(_minimalManifest()..['settings'] = [setting]),
        );
        expect(result.isSuccess, isFalse);
        expect(result.diagnostics.map((diagnostic) => diagnostic.code), [
          if (options == null)
            'manifest.field.missing'
          else
            ///
            // ignore: prefer_if_elements_to_conditional_expressions
            options is List ? 'manifest.setting.options.empty' : 'manifest.field.type_mismatch',
          'manifest.setting.default.not_in_options',
        ]);
        expect(result.diagnostics.map((diagnostic) => diagnostic.path.toString()), [
          r'$.settings[0].options',
          r'$.settings[0].defaultValue',
        ]);
      }
    });

    test(
      'multiselect unreadable choices retain membership-before-duplicate default diagnostics',
      () {
        for (final options in <Object?>[null, 1, <Object?>[]]) {
          final result = const PluginManifestParser().parse(
            jsonEncode(
              _minimalManifest()
                ..['settings'] = [
                  {
                    'id': 'colors',
                    'label': {'en': 'Colors'},
                    'type': 'multiSelect',
                    'options': ?options,
                    'defaultValue': ['unknown', 'unknown'],
                  },
                ],
            ),
          );
          expect(result.manifest, isNull);
          expect(
            result.diagnostics.map((diagnostic) => (diagnostic.code, diagnostic.path.toString())),
            [
              (
                options == null
                    ? 'manifest.field.missing'
                    : options is List
                    ? 'manifest.setting.options.empty'
                    : 'manifest.field.type_mismatch',
                r'$.settings[0].options',
              ),
              ('manifest.setting.default.not_in_options', r'$.settings[0].defaultValue[0]'),
              ('manifest.setting.default.not_in_options', r'$.settings[0].defaultValue[1]'),
              ('manifest.setting.default.duplicate', r'$.settings[0].defaultValue[1]'),
            ],
          );
        }
      },
    );

    test('omitted defaults finish all six declaration kinds without host fallback', () {
      final result = const PluginManifestParser().parse(
        jsonEncode(
          _minimalManifest()
            ..['settings'] = [
              for (final type in ['text', 'secret', 'boolean', 'num', 'select', 'multiSelect'])
                {
                  'id': type,
                  'type': type,
                  'label': {'en': 'Value'},
                  if (type == 'select' || type == 'multiSelect')
                    'options': [
                      {
                        'value': 'red',
                        'label': {'en': 'Red'},
                      },
                    ],
                },
            ],
        ),
      );
      expect(result.diagnostics, isEmpty);
      final definitions = result.manifest!.settings;
      expect(definitions.map((definition) => definition.declaredDefault), [
        null,
        null,
        false,
        null,
        null,
        null,
      ]);
      expect(definitions.map((definition) => definition.required), [
        false,
        false,
        false,
        false,
        false,
        false,
      ]);
      expect(definitions[4].acceptsValue('red'), isTrue);
      expect(definitions[5].acceptsValue(['red']), isTrue);
      expect(definitions[5].acceptsValue(['unknown']), isFalse);
    });
  });
}

Map<String, Object?> _minimalManifest() {
  return <String, Object?>{
    'manifestVersion': 1,
    'id': 'dev.shinga.source',
    'name': 'Source',
    'version': '1.0.0',
    'pluginApiVersion': '>=1.0.0 <2.0.0',
    'entry': 'index.dart',
  };
}
