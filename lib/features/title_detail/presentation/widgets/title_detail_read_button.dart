import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/settings/settings.dart';
import 'package:shinga/features/title_detail/presentation/state/title_detail_controller.dart';
import 'package:shinga/features/title_detail/presentation/widgets/title_detail_edit_dialog.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';
import 'package:url_launcher/url_launcher.dart';

/// Retains reading navigation across adaptive layout replacement.
class TitleDetailReadingScope extends StatefulWidget {
  /// Wraps both layout variants in the reading interaction's lifetime.
  const TitleDetailReadingScope({required this.child, super.key});

  /// Adaptive content that can initiate reading.
  final Widget child;

  /// Starts at most one reading interaction for this detail page.
  static Future<void> open(BuildContext context, String title) =>
      context.findAncestorStateOfType<_TitleDetailReadingScopeState>()!.open(title);

  @override
  State<TitleDetailReadingScope> createState() => _TitleDetailReadingScopeState();
}

class _TitleDetailReadingScopeState extends State<TitleDetailReadingScope> {
  bool _reading = false;

  Future<void> open(String title) async {
    if (_reading) return;
    _reading = true;
    final owner = context.read<TitleDetailCubit>();
    final opened = owner.state.data;
    if (opened == null) {
      _reading = false;
      return;
    }
    final route = ModalRoute.of(context);
    try {
      final initialUrl = await owner.resolveReadUrl(title);
      if (initialUrl == null ||
          !owner.isCurrentReader(opened) ||
          !mounted ||
          route?.isCurrent != true) {
        return;
      }
      final mode = context.read<AppSettingsCubit>().state.settings.readMode;
      if (mode == TitleReadMode.externalBrowser) {
        await launchUrl(Uri.parse(initialUrl), mode: LaunchMode.externalApplication);
        return;
      }
      final newUrl = await context.router.push<String>(WebviewReaderRoute(initialUrl: initialUrl));
      if (!mounted ||
          route?.isCurrent != true ||
          newUrl == null ||
          newUrl.isEmpty ||
          newUrl == initialUrl) {
        return;
      }
      final entry = opened.entry;
      if (entry == null || !owner.isCurrentReader(opened)) return;
      final baseline = owner.state.data!.entry!.userState.progress;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => BlocProvider.value(
          value: owner,
          child: TitleDetailEditDialog.progress(
            target: entry.target,
            baseline: baseline,
            reader: (url: newUrl, opened: entry.userState.progress),
          ),
        ),
      );
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'title detail reading',
        ),
      );
    } finally {
      _reading = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Opens the configured reader and edits saved reading checkpoints.
class TitleDetailReadButton extends StatelessWidget {
  /// Omit [saved] for source-only titles.
  const TitleDetailReadButton({required this.title, required this.saved, super.key});

  /// Resolved search title.
  final String title;

  /// Saved binding and displayed checkpoint.
  final (EntryTarget, Progress)? saved;

  Future<void> _edit(BuildContext context, EntryTarget target, Progress progress) {
    final owner = context.read<TitleDetailCubit>();
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => BlocProvider.value(
        value: owner,
        child: TitleDetailEditDialog.progress(target: target, baseline: progress),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final progress = saved?.$2;
    return Column(
      spacing: AppSpacing.s4,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SaButtonGroup.connected(
          children: [
            SizedBox(
              width: double.infinity,
              child: SaButton.filled(
                label: SaText(t.titleDetail.readButton.readTitle),
                onPressed: () => TitleDetailReadingScope.open(context, title),
              ),
            ),
            if (saved case (final target, final baseline))
              SaIconButton.tonal(
                icon: AppIcons.edit,
                tooltip: t.titleDetail.checkpointDialog.title,
                onPressed: () => _edit(context, target, baseline),
              ),
          ],
        ),
        if (progress != null && (progress.chapter.isNotEmpty || progress.volume.isNotEmpty))
          SaText(
            progress.i18n(t),
            textAlign: TextAlign.center,
            style: AppTextStyle.bodyMedium.copyWith(color: context.colors.onSurfaceVariant),
          ),
      ],
    );
  }
}
