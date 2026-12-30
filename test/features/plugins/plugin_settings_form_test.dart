import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/features/plugins/presentation/state/state.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_settings/plugin_settings_form.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_settings/setting_draft.dart';
import 'package:shinga/i18n/extensions/app_failure_i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late PluginHostPersistence host;
  late PluginManifest manifest;
  late String installation;
  late PluginSettingsView view;
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    directory = await Directory.systemTemp.createTemp('plugin-form-test-');
    host = PluginHostPersistence(
      directory: directory,
      currentLocale: () => LocaleTag.tryParse('en')!,
    );
    installation = host.newInstallationId();
    Map<String, Object?> option(String value) => {
      'value': value,
      'label': {'en': value},
    };
    manifest = const PluginManifestParser()
        .parse(
          jsonEncode({
            'manifestVersion': 1,
            'id': 'dev.example.form',
            'name': 'Form fixture',
            'version': '1.0.0',
            'pluginApiVersion': '>=1.0.0 <2.0.0',
            'entry': 'index.dart',
            'settings': [
              {
                'id': 'caption',
                'type': 'text',
                'label': {'en': 'Caption'},
                'defaultValue': 'initial',
              },
              {
                'id': 'token',
                'type': 'secret',
                'label': {'en': 'Token'},
              },
              {
                'id': 'flag',
                'type': 'boolean',
                'label': {'en': 'Flag'},
                'defaultValue': true,
              },
              {
                'id': 'count',
                'type': 'num',
                'label': {'en': 'Count'},
                'defaultValue': 5,
              },
              {
                'id': 'mode',
                'type': 'select',
                'label': {'en': 'Mode'},
                'options': [option('Choice A'), option('Choice B')],
              },
              {
                'id': 'tags',
                'type': 'multiSelect',
                'label': {'en': 'Tags'},
                'options': [option('Tag A'), option('Tag B')],
              },
            ],
          }),
        )
        .manifest!;
    final initial = await host.readSettings(installation, manifest);
    view = await host.patchSettings(
      installation,
      manifest,
      expectedRevision: initial.revision,
      changes: const [ReplacePluginSecret('token', 'stored-private-token')],
    );
  });
  tearDown(() async {
    await host.dispose();
    await directory.delete(recursive: true);
  });

  test('equal overrides remain resettable after reopening, unlike inherited values', () async {
    final definition = view.definitions.firstWhere((field) => field.id == 'flag');
    final inherited = SettingDraft(definition, view);
    addTearDown(inherited.dispose);
    expect(inherited.canReset, isFalse);
    inherited
      ..change(false)
      ..change(true);
    final saved = await host.patchSettings(
      installation,
      manifest,
      expectedRevision: view.revision,
      changes: [inherited.capture()],
    );
    final reopened = SettingDraft(definition, await host.readSettings(installation, manifest));
    addTearDown(reopened.dispose);
    expect(reopened.value, true);
    expect(reopened.canReset, isTrue);
    reopened.reset();
    expect(reopened.dirty, isTrue);
    expect(reopened.value, true);
    reopened.undo();
    expect(reopened.dirty, isFalse);
    expect(reopened.canReset, isTrue);
    reopened.reset();
    final reset = await host.patchSettings(
      installation,
      manifest,
      expectedRevision: saved.revision,
      changes: [reopened.capture()],
    );
    expect(reset.values['flag'], true);
    expect(reset.overrideIds, isNot(contains('flag')));
    expect(reset.secretsPresent, {'token'});
  });

  testWidgets('six setting kinds publish false zero choices and explicit secret replacement', (
    tester,
  ) async {
    tester.view.resetPhysicalSize();
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    List<PluginSettingChange>? captured;
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Scaffold(
            body: PluginSettingsForm(
              information: (_) => const SizedBox.shrink(),
              view: view,
              isLoading: false,
              onSave: (changes) => captured = changes,
            ),
          ),
        ),
      ),
    );
    final t = LocaleSettings.currentLocale.translations;
    expect(find.text('stored-private-token'), findsNothing);
    expect(find.byType(SaNumericField), findsOneWidget);
    expect(find.text('Choice A'), findsOneWidget);
    await tester.enterText(find.byType(SaFormTextField).first, 'changed');
    await tester.tap(find.byType(SaSwitchListTile));
    await tester.enterText(
      find.descendant(of: find.byType(SaNumericField), matching: find.byType(SaFormTextField)),
      '0',
    );
    await tester.tap(find.text('Choice A'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choice B').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SaListTile, t.plugins.settings.select));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SaCheckboxListTile, 'Tag B'));
    await tester.tap(find.text(t.common.done));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.plugins.settings.change));
    await tester.pump();
    await tester.enterText(
      find.byWidgetPredicate((widget) => widget is SaFormTextField && widget.isPassword),
      'draft-private-token',
    );
    await tester.tap(find.text(t.common.save));
    await tester.pump();
    expect(captured, isNotNull);
    final saved = (await tester.runAsync(
      () => host.patchSettings(
        installation,
        manifest,
        expectedRevision: view.revision,
        changes: captured!,
      ),
    ))!;
    expect(saved.values, {
      'caption': 'changed',
      'flag': false,
      'count': 0,
      'mode': 'Choice B',
      'tags': ['Tag B'],
    });
    expect(saved.secretsPresent, {'token'});
    expect(saved.values.toString(), isNot(contains('private-token')));
    expect(PluginSettingsState(view: saved).toString(), isNot(contains('private-token')));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('secret remove is explicit and incomplete numeric input prevents publication', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    List<PluginSettingChange>? changes;
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: PluginSettingsForm(
              information: (_) => const SizedBox.shrink(),
              view: view,
              isLoading: false,
              onSave: (value) => changes = value,
            ),
          ),
        ),
      ),
    );
    final t = LocaleSettings.currentLocale.translations;
    await tester.enterText(
      find.descendant(of: find.byType(SaNumericField), matching: find.byType(SaFormTextField)),
      '1e-',
    );
    await tester.pump();
    await tester.tap(find.text(t.common.save));
    await tester.pump();
    expect(changes, isNull);
    await tester.enterText(
      find.descendant(of: find.byType(SaNumericField), matching: find.byType(SaFormTextField)),
      '0',
    );
    await tester.tap(find.byTooltip('${t.plugins.settings.more}: Token'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.common.clear));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.common.save));
    await tester.pump();
    expect(changes!.whereType<RemovePluginSetting>().map((c) => c.id), contains('token'));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('provider diagnostic spellings never grant host timeout recovery', (tester) async {
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          home: Builder(
            builder: (context) {
              const unknown = SourceProviderFailure(
                diagnostic: SourceDiagnostic(
                  PluginErrorCategory.pluginException,
                  'timeout.cancelled',
                ),
              );
              return SaText(unknown.toMessage(Translations.of(context)).description);
            },
          ),
        ),
      ),
    );
    expect(find.text(const SourceProviderFailure().toMessage(t).description), findsOneWidget);
    expect(find.text(const SourceTimedOut().toMessage(t).description), findsNothing);
  });
}
