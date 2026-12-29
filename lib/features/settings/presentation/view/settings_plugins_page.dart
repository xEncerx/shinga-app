import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/settings/settings.dart';
import 'package:shinga/features/sync/presentation/widgets/review_badge.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Independent plugin preferences and synchronization entry points.
@RoutePage()
class SettingsPluginsPage extends StatelessWidget {
  /// Creates the plugin settings screen.
  const SettingsPluginsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final syncT = t.sync;
    return SaNavigationScaffold(
      appBar: AppBar(title: SaText(t.settings.plugins.title), leading: const SaBackButton()),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.s),
        children: [
          SaListTile(
            title: SaText(syncT.headers),
            leading: const Icon(Icons.tune),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.router.push(const SettingsBaseHeadersRoute()),
          ),
          const SizedBox(height: AppSpacing.s),
          SaListTile(
            title: SaText(syncT.title),
            leading: const ReviewBadge(child: Icon(Icons.sync)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.router.push(const SyncRoute()),
          ),
        ],
      ),
    );
  }
}

/// Edits the global default headers applied to plugin HTTP requests.
@RoutePage()
class SettingsBaseHeadersPage extends StatelessWidget {
  /// Opens the editor without depending on sync availability.
  const SettingsBaseHeadersPage({super.key});

  @override
  Widget build(BuildContext context) => BlocBuilder<AppSettingsCubit, AppSettingsState>(
    buildWhen: (previous, current) =>
        previous.hasLoaded != current.hasLoaded || previous.failure != current.failure,
    builder: (context, state) {
      if (state.hasLoaded) return const _SettingsPluginsEditor();
      final t = Translations.of(context).settings;
      return Scaffold(
        appBar: AppBar(
          title: SaText(Translations.of(context).sync.headers),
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
  late final PluginHeadersCubit _owner;

  @override
  void initState() {
    super.initState();
    _owner = PluginHeadersCubit(
      context.deps.appSettingsRepository,
      context.deps.validatePluginHeaders,
    );
    final stored = context.read<AppSettingsCubit>().state.settings.pluginHeaders;
    _headers = (stored ?? context.deps.defaultPluginHeaders).entries
        .map((entry) => _HeaderDraft(entry.key, entry.value))
        .toList();
  }

  @override
  void dispose() {
    unawaited(_owner.close());
    super.dispose();
  }

  void _save() => unawaited(
    _owner.save(
      _headers.map((header) => MapEntry(header.name, header.value)),
    ),
  );

  @override
  Widget build(BuildContext context) => BlocBuilder<PluginHeadersCubit, PluginHeadersState>(
    bloc: _owner,
    builder: (context, state) {
      final saving = state is PluginHeaders$Pending;
      final t = Translations.of(context).settings;
      return Scaffold(
        appBar: AppBar(
          title: SaText(Translations.of(context).sync.headers),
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
                          enabled: !saving,
                          onChanged: _owner.edited,
                          onDelete: () => setState(() => _headers.remove(header)),
                        ),
                      if (state is PluginHeaders$Invalid)
                        SaText(
                          t.plugins.invalid,
                          style: AppTextStyle.body.copyWith(color: context.colors.error),
                        ),
                      if (state is PluginHeaders$Failure)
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
                      onPressed: saving
                          ? null
                          : () => setState(() => _headers.add(_HeaderDraft('', ''))),
                      icon: const SaIcon(
                        icon: SaIconSource.huge(HugeIconsStrokeRounded.add01),
                        size: 18,
                      ),
                      label: SaText(t.plugins.add, style: AppTextStyle.buttonS),
                    ),
                    SaPrimaryButton(
                      isLoading: saving,
                      onPressed: saving ? null : _save,
                      child: SaText(t.plugins.save),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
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
