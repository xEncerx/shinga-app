import 'package:auto_route/auto_route.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/settings/settings.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';
import 'package:webview_guardian/webview_guardian.dart';

/// Chapter opening policy and embedded reader controls.
@RoutePage()
class SettingsReadingPage extends StatelessWidget {
  /// Opens reading settings.
  const SettingsReadingPage({super.key});

  @override
  Widget build(BuildContext context) {
    final readerT = context.t.settings.reader;
    final mode = context.select<AppSettingsCubit, TitleReadMode>(
      (owner) => owner.state.settings.readMode,
    );

    return SettingsContent(
      title: readerT.title,
      sliver: SettingsPreferences(
        child: SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpacing.s12,
                children: [SettingsHeading(readerT.readMode.title), _ReadingChoice(mode)],
              ),
            ),
            if (mode == TitleReadMode.webView &&
                AdblockService.supportedPlatforms.contains(defaultTargetPlatform))
              const SliverPadding(
                padding: EdgeInsets.only(top: AppSpacing.s24),
                sliver: AdBlockerPreferences(),
              ),
          ],
        ),
      ),
    );
  }
}

class _ReadingChoice extends StatelessWidget {
  const _ReadingChoice(this.mode);

  final TitleReadMode mode;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final select = context.read<AppSettingsCubit>().changeReadMode;
    const icons = {
      TitleReadMode.webView: SaIconSource.huge(HugeIconsStrokeRounded.browser),
      TitleReadMode.externalBrowser: SaIconSource.huge(HugeIconsStrokeRounded.linkSquare02),
    };

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < MediaQuery.textScalerOf(context).scale(480)) {
          return SaChoiceCards(
            value: mode,
            onChanged: select,
            choices: [
              for (final option in TitleReadMode.values)
                (
                  value: option,
                  label: option.i18n(t, compact: true),
                  preview: SaIcon(icon: icons[option]!),
                ),
            ],
          );
        }
        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: SegmentedButton<TitleReadMode>(
            showSelectedIcon: false,
            selected: {mode},
            onSelectionChanged: (values) => select(values.single),
            style: SegmentedButton.styleFrom(
              selectedBackgroundColor: context.colors.primary,
              selectedForegroundColor: context.colors.onPrimary,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s12,
                vertical: AppSpacing.s12,
              ),
              visualDensity: VisualDensity.standard,
            ),
            segments: [
              for (final option in TitleReadMode.values)
                ButtonSegment(
                  value: option,
                  label: SaText(option.i18n(t)),
                  icon: SaIcon(
                    icon: icons[option]!,
                    color: option == mode ? context.colors.onPrimary : context.colors.onSurface,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
