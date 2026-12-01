import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/plugins/domain/domain.dart';
import 'package:shinga/features/plugins/presentation/state/state.dart';
import 'package:shinga/features/plugins/presentation/widgets/widgets.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Opens user-facing information and manifest settings for one installation.
@RoutePage()
final class PluginInfoPage extends StatelessWidget {
  /// Addresses a concrete installation rather than a mutable plugin ID.
  const PluginInfoPage({required this.reference, super.key});

  /// Installation whose settings and lifecycle are being managed.
  final SourceReference reference;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => PluginSettingsCubit(context.deps.pluginManager, reference),
    child: _PluginInfoBody(reference: reference),
  );
}

final class _PluginInfoBody extends StatefulWidget {
  const _PluginInfoBody({required this.reference});

  final SourceReference reference;

  @override
  State<_PluginInfoBody> createState() => _PluginInfoBodyState();
}

final class _PluginInfoBodyState extends State<_PluginInfoBody> {
  PluginManagerApi? _manager;
  late Stream<List<InstalledPlugin>> _installed;
  bool _noticeShowing = false;
  final Set<int> _acknowledgedRevisions = {};
  int _formEpoch = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final manager = context.deps.pluginManager;
    if (!identical(manager, _manager)) {
      _manager = manager;
      _installed = manager.watchInstalled();
    }
  }

  @override
  Widget build(BuildContext context) {
    final manager = context.deps.pluginManager;
    final t = Translations.of(context);
    final s = t.plugins.settings;

    return BlocListener<PluginSettingsCubit, PluginSettingsState>(
      listenWhen: (previous, current) => previous.operation != current.operation,
      listener: (context, state) {
        if (state.operation case PluginSettings$LifecycleFailure(:final failure)) {
          unawaited(_showFailure(failure));
        } else if (state.operation is PluginSettings$Uninstalled) {
          final route = ModalRoute.of(context);
          if (route != null && route.isActive) Navigator.of(context).removeRoute(route);
        }
      },
      child: StreamBuilder<List<InstalledPlugin>>(
        stream: _installed,
        initialData: manager.installed,
        builder: (_, snapshot) {
          final matches = (snapshot.data ?? const <InstalledPlugin>[]).where(
            (plugin) => plugin.reference == widget.reference,
          );
          if (matches.isEmpty) {
            return Scaffold(
              appBar: AppBar(title: SaText(s.title)),
              body: Center(child: SaStateMessage.warning(title: s.missing)),
            );
          }
          final plugin = matches.first;
          return BlocConsumer<PluginSettingsCubit, PluginSettingsState>(
            listener: (context, state) {
              if (state.operation is PluginSettings$Idle && state.view != null) {
                unawaited(_notice(state.view!));
              }
              if (state.saved) setState(() => _formEpoch++);
            },
            builder: (context, state) {
              final busy = state.isLoading;
              final switchEnable =
                  !busy && (plugin.enabled || plugin.readiness != PluginReadiness.incompatible);

              return Scaffold(
                appBar: AppBar(
                  automaticallyImplyLeading: false,
                  leading: const SaBackButton(),
                  title: SaText(s.title),
                  actions: [
                    Switch(
                      value: plugin.enabled,
                      onChanged: switchEnable
                          ? (value) => unawaited(
                              context.read<PluginSettingsCubit>().setEnabled(enabled: value),
                            )
                          : null,
                    ),
                    SaIconButton(
                      tooltip: t.plugins.logs.title,
                      icon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.fileView)),
                      onPressed: () =>
                          context.router.push(PluginLogsRoute(reference: widget.reference)),
                    ),
                    PopupMenuButton<String>(
                      enabled: !busy,
                      tooltip: s.more,
                      icon: const SaIcon(icon: SaIconSource.material(Icons.more_vert)),
                      onSelected: (_) => unawaited(_confirmUninstall()),
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'uninstall',
                          child: SaText.icon(
                            s.uninstall.action,
                            icon: const SaIconSource.huge(HugeIconsStrokeRounded.trash),
                            style: AppTextStyle.bodyL.copyWith(color: context.colors.error),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                body: PluginSettingsLayout(
                  information: PluginInformation(plugin: plugin),
                  settings: SaSectionCard(
                    headerLabel: SaText(
                      s.parameters,
                      style: AppTextStyle.titleL,
                    ),
                    headerIcon: const SaIcon(
                      icon: SaIconSource.huge(HugeIconsStrokeRounded.settings02),
                    ),
                    contentPadding: const EdgeInsets.all(AppSpacing.l),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (state.failure case final failure?) ...[
                          SaText(
                            failure.toMessage(t).description,
                            style: AppTextStyle.bodyL.copyWith(color: context.colors.error),
                          ),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: SaTextButton(
                              onPressed: busy
                                  ? null
                                  : () {
                                      setState(() => _formEpoch++);
                                      unawaited(context.read<PluginSettingsCubit>().reload());
                                    },
                              child: SaText(t.common.reload),
                            ),
                          ),
                        ],
                        if (state.view case final view?)
                          PluginSettingsForm(
                            key: ValueKey((_formEpoch, view.revision)),
                            view: view,
                            isLoading: busy,
                            saved: state.saved,
                            onSave: (changes) =>
                                unawaited(context.read<PluginSettingsCubit>().save(changes)),
                          ),
                        if (state.isLoading && state.view == null) ...[
                          const SaProgressIndicator(),
                          Center(child: SaText(t.common.loading, style: AppTextStyle.bodyL)),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _notice(PluginSettingsView view) async {
    if (_noticeShowing ||
        view.migratedIds.isEmpty ||
        _acknowledgedRevisions.contains(view.revision)) {
      return;
    }
    _noticeShowing = true;
    final t = Translations.of(context);
    final labels = {
      for (final definition in view.definitions) definition.id: definition.label.resolveLocale(t),
    };
    try {
      await showInfoDialog(
        context,
        t.plugins.settings.migration,
        '${t.plugins.settings.migrationHelp}\n\n${view.migratedIds.map((id) => '• ${labels[id] ?? id}').join('\n')}',
      );
      if (mounted) {
        final owner = context.read<PluginSettingsCubit>();
        if (await owner.acknowledgeMigration(view.revision)) {
          _acknowledgedRevisions.add(view.revision);
        }
      }
    } finally {
      _noticeShowing = false;
      if (mounted) {
        final current = context.read<PluginSettingsCubit>().state;
        if (current.operation is PluginSettings$Idle &&
            current.view?.revision != view.revision &&
            current.view != null) {
          unawaited(_notice(current.view!));
        }
      }
    }
  }

  Future<void> _showFailure(Object error) async {
    final failure = error is AppFailure ? error : const PluginOperationFailed();
    final message = failure.toMessage(Translations.of(context));
    await showInfoDialog(context, message.title, message.description);
  }

  Future<void> _confirmUninstall() async {
    final t = Translations.of(context);
    await showDialog<bool>(
      context: context,
      builder: (_) => SaConfirmationDialog(
        title: t.plugins.settings.uninstall.title,
        description: t.plugins.settings.uninstall.description,
        cancelText: t.common.cancel,
        confirmText: t.plugins.settings.uninstall.action,
        icon: const SaIconSource.huge(HugeIconsStrokeRounded.trash),
        iconColor: context.colors.error,
        onConfirm: () => unawaited(context.read<PluginSettingsCubit>().uninstall()),
      ),
    );
  }
}
