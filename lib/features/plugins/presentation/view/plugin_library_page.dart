import 'package:auto_route/auto_route.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/i18n/strings.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Page for interacting with plugins.
@RoutePage()
final class PluginLibraryPage extends StatefulWidget {
  /// Creates a [PluginLibraryPage] view.
  const PluginLibraryPage({super.key});

  @override
  State<PluginLibraryPage> createState() => _PluginLibraryPageState();
}

final class _PluginLibraryPageState extends State<PluginLibraryPage> {
  bool _isLoading = false;
  PluginManager? _manager;
  late Stream<List<InstalledPlugin>> _installed;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final manager = context.deps.pluginManager;
    if (_manager != manager) {
      _manager = manager;
      _installed = manager.watchInstalled();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    return Scaffold(
      appBar: AppBar(title: SaText(t.plugins.title)),
      floatingActionButton: SaFloatingActionButton(
        isLoading: _isLoading,
        onPressed: _actions,
        child: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.add01)),
      ),
      body: StreamBuilder<List<InstalledPlugin>>(
        stream: _installed,
        initialData: _manager!.installed,
        builder: (context, snapshot) {
          final plugins = snapshot.requireData;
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

  Future<void> _actions() async {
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
    if (selected != true || !mounted) return;
    setState(() => _isLoading = true);
    final installed = await importPluginZip(context, context.deps.pluginManager);
    if (!mounted) return;
    setState(() => _isLoading = false);
    if (installed == null) return;
    if (installed.readiness == PluginReadiness.configurationRequired) {
      await context.router.push(PluginInfoRoute(reference: installed.reference));
    } else {
      await context.router.push(SourceHomeRoute(source: installed.reference));
    }
  }
}
