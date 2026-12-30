import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/settings/presentation/state/network_settings/network_settings.dart';
import 'package:shinga/features/settings/presentation/view/settings_main_page.dart';
import 'package:ui_kit/ui_kit.dart';

/// Keeps the nested navigator mounted when the category rail appears.
@RoutePage()
class SettingsPage extends StatelessWidget {
  /// Opens settings in the active shell tab.
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => NetworkSettingsCubit(context.deps.networkSettings),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final split = constraints.maxWidth >= AppBreakpoints.desktop;
        return SettingsLayout(
          split: split,
          child: AutoRouter(
            builder: (context, child) => Row(
              children: [
                if (split) const SizedBox(width: 248, child: SettingsCategories()),
                Expanded(child: child),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// Shared arrangement of the settings navigator and its destinations.
class SettingsLayout extends InheritedWidget {
  /// Provides the local pane arrangement.
  const SettingsLayout({required this.split, required super.child, super.key});

  /// Whether categories remain visible beside detail.
  final bool split;

  /// Standalone routes are never part of a split navigator.
  static bool splitOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsLayout>()?.split ?? false;

  @override
  bool updateShouldNotify(SettingsLayout oldWidget) => split != oldWidget.split;
}
