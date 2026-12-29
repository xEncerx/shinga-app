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
        padding: const EdgeInsets.all(AppSpacing.s8),
        children: [
          SaListTile(
            title: SaText(syncT.headers),
            leading: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.filterHorizontal)),
            trailing: const SaIcon(icon: AppIcons.forward),
            onTap: () => context.router.push(const SettingsBaseHeadersRoute()),
          ),
          const SizedBox(height: AppSpacing.s8),
          SaListTile(
            title: SaText(syncT.title),
            leading: const ReviewBadge(
              child: SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.arrowReloadHorizontal)),
            ),
            trailing: const SaIcon(icon: AppIcons.forward),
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
          child: state.failure == null ? const SaLoadingIndicator() : SaText(t.plugins.failed),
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
              spacing: AppSpacing.s16,
              children: [
                SaCard(
                  child: SaSection(
                    title: SaText(t.plugins.headersTitle),
                    icon: const SaIcon(
                      icon: AppIcons.plugins,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: AppSpacing.s16,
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
                            style: AppTextStyle.bodyMedium.copyWith(color: context.colors.error),
                          ),
                        if (state is PluginHeaders$Failure)
                          SaText(
                            t.plugins.failed,
                            style: AppTextStyle.bodyMedium.copyWith(color: context.colors.error),
                          ),
                      ],
                    ),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  spacing: AppSpacing.s12,
                  children: [
                    SaButton.text(
                      onPressed: saving
                          ? null
                          : () => setState(() => _headers.add(_HeaderDraft('', ''))),
                      icon: AppIcons.add,
                      label: SaText(t.plugins.add),
                    ),
                    SaButton.filled(
                      isLoading: saving,
                      onPressed: saving ? null : _save,
                      label: SaText(t.plugins.save),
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
      spacing: AppSpacing.s8,
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final fieldWidth = constraints.maxWidth >= AppBreakpoints.tablet
                  ? (constraints.maxWidth - AppSpacing.s16) / 2
                  : constraints.maxWidth;
              return Wrap(
                spacing: AppSpacing.s16,
                runSpacing: AppSpacing.s16,
                children: [
                  SizedBox(
                    width: fieldWidth,
                    child: SaFormTextField(
                      initialValue: header.name,
                      labelText: t.name,
                      enabled: enabled,
                      autocorrect: false,
                      enableSuggestions: false,
                      contentPadding: const EdgeInsets.all(AppSpacing.s16),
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
                      contentPadding: const EdgeInsets.all(AppSpacing.s16),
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
        SaIconButton.standard(
          tone: SaButtonTone.destructive,
          tooltip: t.delete,
          onPressed: enabled ? onDelete : null,
          icon: AppIcons.delete,
        ),
      ],
    );
  }
}
