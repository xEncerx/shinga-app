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
    final t = context.t;
    final syncT = t.sync;
    return SaNavigationScaffold(
      appBar: AppBar(title: SaText(t.settings.plugins.title), leading: const SaBackButton()),
      body: SafeArea(
        child: SettingsContent(
          child: SaListGroup(
            children: [
              SaListTile(
                title: SaText(syncT.headers),
                leading: const SaIcon(
                  icon: SaIconSource.huge(HugeIconsStrokeRounded.filterHorizontal),
                ),
                trailing: const SaIcon(icon: AppIcons.forward),
                onTap: () => context.router.push(const SettingsBaseHeadersRoute()),
              ),
              SaListTile(
                title: SaText(syncT.title),
                leading: const ReviewBadge(
                  child: SaIcon(
                    icon: SaIconSource.huge(HugeIconsStrokeRounded.arrowReloadHorizontal),
                  ),
                ),
                trailing: const SaIcon(icon: AppIcons.forward),
                onTap: () => context.router.push(const SyncRoute()),
              ),
            ],
          ),
        ),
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
  Widget build(BuildContext context) => SaNavigationScaffold(
    appBar: AppBar(
      title: SaText(context.t.settings.plugins.headersTitle),
      leading: const SaBackButton(),
    ),
    body: BlocBuilder<AppSettingsCubit, AppSettingsState>(
      buildWhen: (previous, current) =>
          previous.hasLoaded != current.hasLoaded || previous.failure != current.failure,
      builder: (context, state) {
        if (!state.hasLoaded) {
          return SafeArea(
            child: Center(
              child: state.failure == null
                  ? const SaLoadingIndicator()
                  : SaStateMessage.error(title: context.t.settings.plugins.loadFailed),
            ),
          );
        }
        return BlocProvider(
          create: (context) => PluginHeadersCubit(
            context.deps.appSettingsRepository,
            context.deps.validatePluginHeaders,
          ),
          child: const _Headers(),
        );
      },
    ),
  );
}

class _HeaderDraft {
  _HeaderDraft(this.name, this.value);
  String name;
  String value;
}

class _Headers extends StatefulWidget {
  const _Headers();

  @override
  State<_Headers> createState() => _HeadersState();
}

class _HeadersState extends State<_Headers> {
  late final PluginHeadersCubit _owner = context.read<PluginHeadersCubit>();
  late final List<_HeaderDraft> _headers =
      (context.read<AppSettingsCubit>().state.settings.pluginHeaders ??
              context.deps.defaultPluginHeaders)
          .entries
          .map((entry) => _HeaderDraft(entry.key, entry.value))
          .toList();

  void _edit(VoidCallback change) {
    _owner.edited();
    setState(change);
  }

  @override
  Widget build(BuildContext context) => BlocConsumer<PluginHeadersCubit, PluginHeadersState>(
    listener: (context, state) {
      if (state is PluginHeaders$Failure && ModalRoute.isCurrentOf(context) == true) {
        ScaffoldMessengerHelper.showError(
          context: context,
          title: context.t.settings.plugins.failed,
        );
      }
    },
    builder: (context, state) {
      final saving = state is PluginHeaders$Pending;
      final pluginsT = context.t.settings.plugins;
      return SafeArea(
        child: SettingsContent(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.s12,
            children: [
              for (final (index, header) in _headers.indexed)
                _HeaderRow(
                  key: ObjectKey(header),
                  header: header,
                  enabled: !saving,
                  problem: state is PluginHeaders$Invalid && state.index == index
                      ? state.problem
                      : null,
                  onChanged: _owner.edited,
                  onDelete: () => _edit(() => _headers.remove(header)),
                ),
              OverflowBar(
                spacing: AppSpacing.s8,
                overflowSpacing: AppSpacing.s8,
                alignment: MainAxisAlignment.spaceBetween,
                overflowAlignment: OverflowBarAlignment.end,
                children: [
                  SaButton.tonal(
                    onPressed: saving
                        ? null
                        : () => _edit(() => _headers.add(_HeaderDraft('', ''))),
                    icon: AppIcons.add,
                    label: SaText(pluginsT.add),
                  ),
                  SaButton.filled(
                    size: SaButtonSize.medium,
                    isLoading: saving,
                    onPressed: saving
                        ? null
                        : () => _owner.save(
                            _headers.map((header) => MapEntry(header.name, header.value)),
                          ),
                    label: SaText(pluginsT.save),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _HeaderRow extends StatefulWidget {
  const _HeaderRow({
    required this.header,
    required this.enabled,
    required this.problem,
    required this.onChanged,
    required this.onDelete,
    super.key,
  });

  final _HeaderDraft header;
  final bool enabled;
  final HeaderProblem? problem;
  final VoidCallback onChanged;
  final VoidCallback onDelete;

  @override
  State<_HeaderRow> createState() => _HeaderRowState();
}

class _HeaderRowState extends State<_HeaderRow> {
  @override
  void didUpdateWidget(_HeaderRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.problem != null && widget.problem != oldWidget.problem) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.problem != null) Scrollable.ensureVisible(context);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final pluginsT = context.t.settings.plugins;
    final header = widget.header;
    return SaCard(
      padding: const EdgeInsets.all(AppSpacing.s12),
      child: Row(
        spacing: AppSpacing.s8,
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide =
                    constraints.maxWidth >=
                    AppBreakpoints.tablet * MediaQuery.textScalerOf(context).scale(16) / 16;
                final width = wide
                    ? (constraints.maxWidth - AppSpacing.s12) / 2
                    : constraints.maxWidth;
                return Wrap(
                  spacing: AppSpacing.s12,
                  runSpacing: AppSpacing.s12,
                  children: [
                    SizedBox(
                      width: width,
                      child: SaFormTextField(
                        initialValue: header.name,
                        decoration: InputDecoration(
                          labelText: pluginsT.name,
                          errorText: switch (widget.problem) {
                            HeaderProblem.name => pluginsT.invalidName,
                            HeaderProblem.duplicate => pluginsT.duplicate,
                            _ => null,
                          },
                        ),
                        errorMaxLines: 6,
                        enabled: widget.enabled,
                        autocorrect: false,
                        enableSuggestions: false,
                        onChanged: (value) {
                          header.name = value;
                          widget.onChanged();
                        },
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: SaFormTextField(
                        initialValue: header.value,
                        decoration: InputDecoration(
                          labelText: pluginsT.value,
                          errorText: switch (widget.problem) {
                            HeaderProblem.value => pluginsT.invalidValue,
                            HeaderProblem.budget => pluginsT.tooLarge,
                            _ => null,
                          },
                        ),
                        errorMaxLines: 6,
                        enabled: widget.enabled,
                        autocorrect: false,
                        enableSuggestions: false,
                        onChanged: (value) {
                          header.value = value;
                          widget.onChanged();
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
            tooltip: pluginsT.delete,
            onPressed: widget.enabled ? widget.onDelete : null,
            icon: AppIcons.delete,
          ),
        ],
      ),
    );
  }
}
