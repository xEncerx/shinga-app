import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/settings/presentation/widgets/settings_content.dart';
import 'package:shinga/features/settings/settings.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Edits the global default headers applied to plugin HTTP requests.
@RoutePage()
class SettingsPluginsPage extends StatelessWidget {
  /// Creates the plugin settings screen.
  const SettingsPluginsPage({super.key});

  @override
  Widget build(BuildContext context) => BlocBuilder<AppSettingsCubit, AppSettingsState>(
    buildWhen: (previous, current) =>
        previous.hasLoaded != current.hasLoaded || previous.failure != current.failure,
    builder: (context, state) {
      if (state.hasLoaded) return const _SettingsPluginsEditor();
      final t = Translations.of(context).settings;
      return Scaffold(
        appBar: AppBar(
          title: SaText('${t.sectionName} | ${t.plugins.title}'),
          leading: const SaBackButton(),
        ),
        body: Center(
          child: state.failure == null ? const SaProgressIndicator() : SaText(t.plugins.failed),
        ),
      );
    },
  );
}

class _SettingsPluginsEditor extends StatefulWidget {
  const _SettingsPluginsEditor();
  @override
  State<_SettingsPluginsEditor> createState() => _SettingsPluginsPageState();
}

class _HeaderDraft {
  _HeaderDraft(this.name, this.value);
  String name;
  String value;
}

class _SettingsPluginsPageState extends State<_SettingsPluginsEditor> {
  late final List<_HeaderDraft> _headers;
  bool _saving = false;
  bool _invalid = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    final stored = context.read<AppSettingsCubit>().state.settings.pluginHeaders;
    _headers = (stored ?? context.deps.defaultPluginHeaders).entries
        .map((entry) => _HeaderDraft(entry.key, entry.value))
        .toList();
  }

  Future<void> _save() async {
    Map<String, String> headers;
    try {
      headers = context.deps.validatePluginHeaders(
        _headers.map((header) => MapEntry(header.name, header.value)),
      );
    } on Object {
      setState(() => _invalid = true);
      return;
    }
    setState(() {
      _saving = true;
      _invalid = false;
      _failed = false;
    });
    final result = await context.deps.appSettingsRepository.updateSettings(
      (current) => current.copyWith(pluginHeaders: headers),
    );
    if (!mounted) return;
    result.foldVoid(
      (_) => setState(() {
        _failed = true;
        _saving = false;
      }),
      () => setState(() => _saving = false),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context).settings;
    return Scaffold(
      appBar: AppBar(
        title: SaText('${t.sectionName} | ${t.plugins.title}'),
        leading: const SaBackButton(),
      ),
      body: SafeArea(
        child: SettingsContent(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.l,
            children: [
              SaSectionCard(
                headerLabel: SaText(t.plugins.headersTitle),
                headerIcon: const SaIcon(
                  icon: SaIconSource.huge(HugeIconsStrokeRounded.puzzle),
                ),
                contentPadding: const EdgeInsets.all(AppSpacing.l),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: AppSpacing.l,
                  children: [
                    for (final header in _headers)
                      _HeaderRow(
                        key: ObjectKey(header),
                        header: header,
                        enabled: !_saving,
                        onChanged: () {
                          if (_invalid || _failed) {
                            setState(() {
                              _invalid = false;
                              _failed = false;
                            });
                          }
                        },
                        onDelete: () => setState(() => _headers.remove(header)),
                      ),
                    if (_invalid)
                      SaText(
                        t.plugins.invalid,
                        style: AppTextStyle.body.copyWith(color: context.colors.error),
                      ),
                    if (_failed)
                      SaText(
                        t.plugins.failed,
                        style: AppTextStyle.body.copyWith(color: context.colors.error),
                      ),
                  ],
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                spacing: AppSpacing.m,
                children: [
                  SaTextButton.icon(
                    onPressed: _saving
                        ? null
                        : () => setState(() => _headers.add(_HeaderDraft('', ''))),
                    icon: const SaIcon(
                      icon: SaIconSource.huge(HugeIconsStrokeRounded.add01),
                      size: 18,
                    ),
                    label: SaText(t.plugins.add, style: AppTextStyle.buttonS),
                  ),
                  SaPrimaryButton(
                    isLoading: _saving,
                    onPressed: _saving ? null : _save,
                    child: SaText(t.plugins.save),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({
    required this.header,
    required this.enabled,
    required this.onChanged,
    required this.onDelete,
    super.key,
  });

  final _HeaderDraft header;
  final bool enabled;
  final VoidCallback onChanged;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context).settings.plugins;
    return Row(
      spacing: AppSpacing.s,
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final fieldWidth = constraints.maxWidth >= AppBreakpoints.tablet
                  ? (constraints.maxWidth - AppSpacing.l) / 2
                  : constraints.maxWidth;
              return Wrap(
                spacing: AppSpacing.l,
                runSpacing: AppSpacing.l,
                children: [
                  SizedBox(
                    width: fieldWidth,
                    child: SaFormTextField(
                      initialValue: header.name,
                      labelText: t.name,
                      enabled: enabled,
                      autocorrect: false,
                      enableSuggestions: false,
                      contentPadding: const EdgeInsets.all(AppSpacing.l),
                      onChanged: (value) {
                        header.name = value;
                        onChanged();
                      },
                    ),
                  ),
                  SizedBox(
                    width: fieldWidth,
                    child: SaFormTextField(
                      initialValue: header.value,
                      labelText: t.value,
                      enabled: enabled,
                      autocorrect: false,
                      enableSuggestions: false,
                      contentPadding: const EdgeInsets.all(AppSpacing.l),
                      onChanged: (value) {
                        header.value = value;
                        onChanged();
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        SaIconButton(
          tooltip: t.delete,
          onPressed: enabled ? onDelete : null,
          icon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.delete01)),
        ),
      ],
    );
  }
}
