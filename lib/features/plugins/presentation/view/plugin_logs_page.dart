import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/plugins/domain/domain.dart';
import 'package:shinga/features/plugins/presentation/infrastructure/plugin_log_text.dart';
import 'package:shinga/features/plugins/presentation/presentation.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Diagnostics for one concrete installation.
@RoutePage()
final class PluginLogsPage extends StatefulWidget {
  /// Opens logs for the supplied installation.
  const PluginLogsPage({required this.reference, super.key});

  /// Installation identity.
  final SourceReference reference;

  @override
  State<PluginLogsPage> createState() => _PluginLogsPageState();
}

enum _LogAction { reverse, copyAll, copyFiltered, collapse, clear, export }

final class _PluginLogsPageState extends State<PluginLogsPage> with WidgetsBindingObserver {
  PluginManagerApi? _manager;
  PluginLogsController? _controller;
  bool _foreground = true;
  final _listInteractions = PluginLogInteractions();
  final _query = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _manager ??= context.deps.pluginManager;
    _controller ??= PluginLogsController(_manager!, widget.reference);
    _syncActivity();
  }

  void _syncActivity() =>
      _controller?.setActive(_foreground && (ModalRoute.of(context)?.isCurrent ?? false));

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _syncActivity();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _listInteractions.dispose();
    _query.dispose();
    final controller = _controller;
    if (controller != null) unawaited(_closeController(controller));
    super.dispose();
  }

  Future<void> _closeController(PluginLogsController controller) async {
    try {
      await controller.close();
    } on Object catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack, library: 'plugin logs'),
      );
    }
  }

  void _failure() {
    if (!mounted) return;
    ScaffoldMessengerHelper.showError(
      context: context,
      title: Translations.of(context).plugins.logs.actionFailure,
    );
  }

  Future<void> _actions() async {
    final t = Translations.of(context);

    final action = await showSaAdaptiveSurface<_LogAction>(
      context: context,
      barrierLabel: t.common.close,
      builder: (surfaceContext) => BlocBuilder<PluginLogsController, PluginLogsState>(
        bloc: _controller,
        builder: (_, state) {
          final logs = t.plugins.logs;
          final count = state.view?.entries.length ?? 0;
          final available = !state.failed && count > 0;
          final filtered = state.filtered.length;
          return SaAdaptiveSurface(
            title: logs.actions,
            closeLabel: t.common.close,
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpacing.s20,
              children: [
                SaSection(
                  title: SaText(logs.display),
                  child: SaListGroup(
                    children: [
                      _ActionRow(
                        label: state.newestFirst ? logs.oldest : logs.newest,
                        icon: const SaIconSource.huge(
                          HugeIconsStrokeRounded.arrowDataTransferVertical,
                        ),
                        action: _LogAction.reverse,
                        enabled: available && count > 1,
                      ),
                      _ActionRow(
                        label: logs.collapseAll,
                        icon: AppIcons.collapse,
                        action: _LogAction.collapse,
                        enabled: available && _listInteractions.canCollapse,
                      ),
                    ],
                  ),
                ),
                SaSection(
                  title: SaText(logs.data),
                  child: SaListGroup(
                    children: [
                      _ActionRow(
                        label: logs.copyAll,
                        icon: AppIcons.copy,
                        action: _LogAction.copyAll,
                        enabled: available,
                      ),
                      if (filtered < count)
                        _ActionRow(
                          label: logs.copyFiltered,
                          icon: AppIcons.copy,
                          action: _LogAction.copyFiltered,
                          enabled: available && filtered > 0,
                        ),
                      SaListTile(
                        leading: const SaIcon(icon: AppIcons.share),
                        title: SaText(logs.export),
                        enabled: available && state.export is! PluginLogExport$Pending,
                        onTap: () {
                          unawaited(_controller!.export(savePluginLogReport));
                          Navigator.of(surfaceContext).pop(_LogAction.export);
                        },
                      ),
                    ],
                  ),
                ),
                SaListTile.standalone(
                  enabled: available,
                  leading: SaIcon(
                    icon: AppIcons.delete,
                    color: available ? context.colors.error : null,
                  ),
                  title: SaText(
                    logs.clear,
                    style: available
                        ? AppTextStyle.titleSmall.copyWith(color: context.colors.error)
                        : null,
                  ),
                  onTap: () => Navigator.of(surfaceContext).pop(_LogAction.clear),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (!mounted || action == null || action == _LogAction.export) return;
    final controller = _controller!..refresh();
    if (controller.state.failed) return;
    switch (action) {
      case _LogAction.reverse:
        controller.reverse();
      case _LogAction.copyAll:
      case _LogAction.copyFiltered:
        final entries = action == _LogAction.copyAll
            ? controller.state.ordered
            : controller.state.filtered;
        if (entries.isEmpty) return;
        await SaClipboard.copy(
          context: context,
          getTextToCopy: () => entries.map((entry) => entry.copyText).join('\n\n'),
          copiedMessage: t.plugins.settings.copied,
          copyFailedMessage: t.plugins.settings.copyFailed,
        );
      case _LogAction.collapse:
        _listInteractions.collapse();
      case _LogAction.clear:
        controller.clear();
        _listInteractions.collapse();
      case _LogAction.export:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context).plugins.logs;
    return BlocListener<PluginLogsController, PluginLogsState>(
      bloc: _controller,
      listenWhen: (previous, current) =>
          previous.export != current.export && current.export is PluginLogExport$Failure,
      listener: (_, _) => _failure(),
      child: Scaffold(
        appBar: AppBar(
          leading: const SaBackButton(),
          title: SaText(t.title),
          actions: [
            SaIconButton.standard(
              tooltip: t.actions,
              icon: AppIcons.more,
              onPressed: () => unawaited(_actions()),
            ),
          ],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.s12).copyWith(bottom: 0),
            child: BlocBuilder<PluginLogsController, PluginLogsState>(
              bloc: _controller,
              builder: (context, state) => state.failed
                  ? Center(child: SaStateMessage.error(title: t.failure))
                  : Column(
                      spacing: AppSpacing.s8,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SaTextField(
                          controller: _query,
                          hintText: t.search,
                          suffixIcon: state.query.isEmpty
                              ? null
                              : SaIconButton.standard(
                                  tooltip: Translations.of(context).common.clear,
                                  icon: AppIcons.close,
                                  onPressed: () {
                                    _query.clear();
                                    _controller!.search('');
                                  },
                                ),
                          prefixIcon: const SaIcon(icon: AppIcons.search),
                          onChanged: _controller!.search,
                        ),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            spacing: AppSpacing.s8,
                            children: [
                              SaChip(
                                label: Translations.of(context).common.all,
                                selected: state.levels.isEmpty,
                                onTap: _controller!.showAllLevels,
                              ),
                              for (final level in ['debug', 'info', 'warn', 'error'])
                                SaChip(
                                  label: '${level[0].toUpperCase()}${level.substring(1)}',
                                  selected: state.levels.contains(level),
                                  onTap: () => _controller!.toggleLevel(level),
                                ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: PluginLogList(
                            key: ValueKey((state.query, state.levels, state.newestFirst)),
                            interactions: _listInteractions,
                            entries: state.view?.entries ?? const [],
                            visible: state.filtered,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.label,
    required this.icon,
    required this.action,
    required this.enabled,
  });

  final String label;
  final SaIconSource icon;
  final _LogAction action;
  final bool enabled;

  @override
  Widget build(BuildContext context) => SaListTile(
    title: SaText(label),
    leading: SaIcon(icon: icon),
    enabled: enabled,
    onTap: () => Navigator.of(context).pop(action),
  );
}
