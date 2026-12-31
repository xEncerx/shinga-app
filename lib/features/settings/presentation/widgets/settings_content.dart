import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/settings/presentation/state/state.dart';
import 'package:shinga/features/settings/presentation/view/settings_page.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// A single, independently scrolling settings destination.
class SettingsContent extends StatelessWidget {
  /// Nested destinations always retain Back, even in a split layout.
  const SettingsContent({
    required this.title,
    required Widget sliver,
    this.actions,
    this.nested = false,
    super.key,
  }) : _content = sliver,
       _centered = false;

  /// Centers a box in the safe viewport and scrolls only when it overflows.
  const SettingsContent.centered({
    required this.title,
    required Widget child,
    this.actions,
    this.nested = false,
    super.key,
  }) : _content = child,
       _centered = true;

  /// Localized destination title.
  final String title;

  final Widget _content;
  final bool _centered;

  /// Destination actions.
  final List<Widget>? actions;

  /// Whether Back leads to a category detail.
  final bool nested;

  @override
  Widget build(BuildContext context) {
    final split = SettingsLayout.splitOf(context);
    final padding = EdgeInsets.all(split ? AppSpacing.s24 : AppSpacing.s16);
    return Align(
      alignment: AlignmentDirectional.topStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 808),
        child: SaNavigationScaffold(
          appBar: AppBar(
            centerTitle: split,
            automaticallyImplyLeading: false,
            leading: nested || !split ? const SaBackButton() : null,
            titleSpacing: split && !nested ? AppSpacing.s24 : null,
            title: SaText(title),
            actions: actions,
          ),
          body: CustomScrollView(
            primary: false,
            slivers: [
              if (_centered)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: SafeArea(
                    child: Padding(
                      padding: padding,
                      child: Center(child: _content),
                    ),
                  ),
                )
              else
                SliverSafeArea(
                  sliver: SliverPadding(padding: padding, sliver: _content),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Section heading shared by settings choices.
class SettingsHeading extends StatelessWidget {
  /// Creates a localized heading.
  const SettingsHeading(this.text, {super.key});

  /// Heading text.
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: SaText(text, style: AppTextStyle.titleMedium.copyWith(color: context.colors.primary)),
  );
}

/// Suppresses effects from detail pages retained behind another tab or route.
bool settingsVisible(BuildContext context) =>
    ModalRoute.isCurrentOf(context) == true &&
    context.router.root.topRoute.name == context.routeData.name;

/// Observe preference failures once, on the active destination only.
class SettingsPreferences extends StatelessWidget {
  /// Waits for the initial settings snapshot before allowing edits.
  const SettingsPreferences({required this.child, super.key});

  /// Content sliver dependent on the stored preferences.
  final Widget child;

  @override
  Widget build(BuildContext context) => BlocConsumer<AppSettingsCubit, AppSettingsState>(
    listenWhen: (before, after) =>
        after.hasLoaded && before.failure != after.failure && after.failure != null,
    listener: (context, state) {
      if (!settingsVisible(context)) return;
      final message = state.failure!.toMessage(context.t);
      ScaffoldMessengerHelper.showError(
        context: context,
        title: message.title,
        subtitle: message.description,
      );
    },
    buildWhen: (before, after) => before.hasLoaded != after.hasLoaded || !after.hasLoaded,
    builder: (context, state) {
      if (state.hasLoaded) return child;
      final failure = state.failure;
      final t = context.t;
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: failure == null
              ? const SaLoadingIndicator()
              : SaStateMessage.error(
                  title: failure.toMessage(t).title,
                  buttonText: t.common.retry,
                  onPressed: context.read<AppSettingsCubit>().retryLoading,
                ),
        ),
      );
    },
  );
}
