import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/plugins/domain/domain.dart';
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
  bool _saving = false;
  final _listInteractions = PluginLogInteractions();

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

  void _reportFailure(Object error, StackTrace stack) {
    if (error is! AppFailure) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack, library: 'plugin logs'),
      );
    }
    _failure();
  }

  void _failure() {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: SaText(Translations.of(context).plugins.logs.actionFailure)));
  }

  Future<void> _export(PluginLogReport report) async {
    if (_saving) return;
    try {
      setState(() => _saving = true);
      final bytes = await report.encode();
      await savePluginLogReport(bytes);
    } on Object catch (error, stack) {
      _reportFailure(error, stack);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _actions() async {
    final t = Translations.of(context);
    PluginLogReport? captured;

    final action = await showSaAdaptiveSurface<_LogAction>(
      context: context,
      barrierLabel: t.common.close,
      builder: (surfaceContext) => SaAdaptiveSurface(
        title: t.plugins.logs.actions,
        closeLabel: t.common.close,
        content: Column(
          children: [
            SaListTile(
              leading: const SaIcon(
                icon: SaIconSource.huge(HugeIconsStrokeRounded.arrowDataTransferVertical),
              ),
              title: SaText(t.plugins.logs.reverse),
              tileColor: Colors.transparent,
              onTap: () => context.router.pop(_LogAction.reverse),
            ),
            SaListTile(
              leading: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.copy01)),
              title: SaText(t.plugins.logs.copyAll),
              tileColor: Colors.transparent,
              onTap: () => context.router.pop(_LogAction.copyAll),
            ),
            SaListTile(
              leading: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.copy01)),
              title: SaText(t.plugins.logs.copyFiltered),
              tileColor: Colors.transparent,
              onTap: () => context.router.pop(_LogAction.copyFiltered),
            ),
            SaListTile(
              leading: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.view)),
              title: SaText(t.plugins.logs.collapseAll),
              tileColor: Colors.transparent,
              onTap: () => context.router.pop(_LogAction.collapse),
            ),
            SaListTile(
              leading: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.trash)),
              title: SaText(t.plugins.logs.clear),
              tileColor: Colors.transparent,
              onTap: () => context.router.pop(_LogAction.clear),
            ),
            SaListTile(
              leading: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.share03)),
              title: SaText(t.plugins.logs.export),
              tileColor: Colors.transparent,
              onTap: () {
                try {
                  final plugin = _manager!.installed
                      .where((item) => item.reference == widget.reference)
                      .firstOrNull;
                  if (plugin == null) throw const SourceStaleInstallation();
                  captured = PluginLogReport(plugin, _manager!.readLogs(widget.reference));
                  context.router.pop(_LogAction.export);
                } on Object catch (error, stack) {
                  _reportFailure(error, stack);
                  context.router.pop();
                  return;
                }
              },
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == _LogAction.export) {
      if (captured != null) await _export(captured!);
      return;
    }
    final controller = _controller!..refresh();
    if (controller.state.failed) return;
    switch (action) {
      case _LogAction.reverse:
        controller.reverse();
      case _LogAction.copyAll:
        await _listInteractions.copy(controller.state.ordered);
      case _LogAction.copyFiltered:
        await _listInteractions.copy(controller.state.filtered);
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
    return Scaffold(
      appBar: AppBar(
        leading: const SaBackButton(),
        title: SaText(t.title),
        actions: [
          SaIconButton(
            tooltip: t.actions,
            icon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.moreVertical)),
            onPressed: () => unawaited(_actions()),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.m).copyWith(bottom: 0),
          child: BlocBuilder<PluginLogsController, PluginLogsState>(
            bloc: _controller,
            builder: (context, state) => state.failed
                ? Center(child: SaStateMessage.error(title: t.failure))
                : Column(
                    spacing: AppSpacing.s,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          spacing: AppSpacing.s,
                          children: [
                            for (final level in ['debug', 'info', 'warn', 'error'])
                              SaChip(
                                label: level,
                                leadingIcon: state.levels.contains(level)
                                    ? const SaIconSource.huge(
                                        HugeIconsStrokeRounded.check,
                                      )
                                    : null,
                                onTap: () => _controller!.toggleLevel(level),
                              ),
                          ],
                        ),
                      ),
                      SaTextField(
                        labelText: t.search,
                        prefixIcon: const SaIcon(
                          icon: SaIconSource.huge(HugeIconsStrokeRounded.search01),
                        ),
                        onChanged: _controller!.search,
                      ),
                      const SizedBox(),
                      Expanded(
                        child: PluginLogList(
                          interactions: _listInteractions,
                          entries: state.ordered,
                          visible: state.filtered,
                          onFailure: _failure,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
