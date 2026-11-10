import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/plugins/domain/domain.dart';
import 'package:shinga/features/plugins/presentation/state/state.dart';
import 'package:shinga/features/plugins/presentation/view/plugin_import_dialog.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_card.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Page for interacting with plugins.
@RoutePage()
final class PluginLibraryPage extends StatelessWidget {
  /// Creates a [PluginLibraryPage] view.
  const PluginLibraryPage({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => PluginLibraryController(context.deps.pluginManager),
    child: const _PluginLibraryView(),
  );
}

final class _PluginLibraryView extends StatelessWidget {
  const _PluginLibraryView();

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    return Scaffold(
      appBar: AppBar(title: SaText(t.plugins.title)),
      floatingActionButton: BlocBuilder<PluginLibraryController, PluginLibraryState>(
        builder: (context, state) => SaFloatingActionButton(
          isLoading: state.importing,
          onPressed: () => _actions(context),
          child: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.add01)),
        ),
      ),
      body: BlocBuilder<PluginLibraryController, PluginLibraryState>(
        builder: (context, state) {
          final plugins = state.plugins;
          if (plugins.isEmpty) {
            return Center(
              child: SaStateMessage.empty(title: t.plugins.pluginListEmpty),
            );
          }
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.m),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final columns =
                    ((constraints.maxWidth + AppSpacing.xs) /
                            (PluginCard.defaultWidth + AppSpacing.xs))
                        .floor();
                return GridView.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns > 0 ? columns : 1,
                    mainAxisExtent: PluginCard.defaultHeight,
                    mainAxisSpacing: AppSpacing.s,
                    crossAxisSpacing: AppSpacing.xs,
                  ),
                  itemCount: plugins.length,
                  itemBuilder: (_, index) => Align(
                    child: PluginCard(
                      key: ValueKey(plugins[index].reference),
                      plugin: plugins[index],
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  Future<void> _actions(BuildContext context) async {
    final t = Translations.of(context);
    final selected = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => SaAppDialog(
        title: SaText(t.plugins.addPlugin.title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SaPrimaryButton(
              width: double.infinity,
              onPressed: () => dialogContext.router.pop(true),
              child: SaText(t.plugins.addPlugin.importZip),
            ),
          ],
        ),
        actions: [
          SaTextButton(
            onPressed: () => dialogContext.router.pop(false),
            child: SaText(t.common.cancel),
          ),
        ],
      ),
    );
    if (selected != true || !context.mounted) return;
    final installed = await context.read<PluginLibraryController>().runImport(
      () => importPluginZip(context, context.deps.pluginManager),
    );
    if (!context.mounted || installed == null) return;
    if (installed.readiness == PluginReadiness.configurationRequired) {
      await context.router.push(PluginInfoRoute(reference: installed.reference));
    } else {
      await context.router.push(SourceHomeRoute(source: installed.reference));
    }
  }
}
