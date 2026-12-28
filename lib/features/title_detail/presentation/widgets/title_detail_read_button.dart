import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/settings/settings.dart';
import 'package:shinga/features/title_detail/presentation/state/title_detail_controller.dart';
import 'package:shinga/features/title_detail/presentation/widgets/title_detail_edit_dialog.dart';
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
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => BlocProvider.value(
          value: owner,
          child: TitleDetailEditDialog(
            kind: TitleDetailEditKind.returnedUrl,
            value: newUrl,
            target: entry.target,
            openedProgress: entry.userState.progress,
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
class TitleDetailReadButton extends StatefulWidget {
  /// Creates reading controls with optional saved-membership editing.
  const TitleDetailReadButton({
    required this.title,
    super.key,
    this.savedUrl,
    this.target,
    this.chapter = '',
    this.volume = '',
  });

  /// Resolved search title.
  final String title;

  /// Saved reading URL, when available.
  final String? savedUrl;

  /// Membership captured for personal edits, or null for an unsaved title.
  final EntryTarget? target;

  /// Verbatim manual chapter checkpoint.
  final String chapter;

  /// Verbatim manual volume checkpoint.
  final String volume;

  @override
  State<TitleDetailReadButton> createState() => _TitleDetailReadButtonState();
}

class _TitleDetailReadButtonState extends State<TitleDetailReadButton> {
  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    return Column(
      spacing: AppSpacing.xs,
      children: [
        Row(
          spacing: AppSpacing.xs,
          children: [
            Expanded(
              child: SaPrimaryButton.icon(
                width: double.infinity,
                label: SaText(t.titleDetail.readButton.readTitle),
                icon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.bookOpen02)),
                onPressed: () => TitleDetailReadingScope.open(context, widget.title),
                onLongPress: widget.target == null ? null : _openEditLinkDialog,
              ),
            ),
            if (widget.target != null)
              SaIconButton(
                icon: const SaIcon(icon: SaIconSource.material(Icons.edit_note_rounded)),
                tooltip: t.titleDetail.checkpointDialog.title,
                onPressed: _openCheckpoint,
              ),
          ],
        ),
        if (widget.target != null)
          SaText(
            t.titleDetail.readButton.longPressAction,
            textAlign: TextAlign.center,
            style: AppTextStyle.captionS.copyWith(color: context.colors.onSurfaceVariant),
          ),
        if (widget.chapter.isNotEmpty || widget.volume.isNotEmpty)
          Wrap(
            spacing: AppSpacing.s,
            children: [
              if (widget.chapter.isNotEmpty)
                SaText(
                  '${t.titleDetail.checkpointDialog.chapter}: ${widget.chapter}',
                  style: AppTextStyle.captionS,
                ),
              if (widget.volume.isNotEmpty)
                SaText(
                  '${t.titleDetail.checkpointDialog.volume}: ${widget.volume}',
                  style: AppTextStyle.captionS,
                ),
            ],
          ),
      ],
    );
  }

  Future<void> _openEditLinkDialog() {
    final owner = context.read<TitleDetailCubit>();
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => BlocProvider.value(
        value: owner,
        child: TitleDetailEditDialog(
          kind: TitleDetailEditKind.url,
          value: widget.savedUrl ?? '',
          target: widget.target!,
        ),
      ),
    );
  }

  Future<void> _openCheckpoint() {
    final owner = context.read<TitleDetailCubit>();
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => BlocProvider.value(
        value: owner,
        child: TitleDetailEditDialog(
          kind: TitleDetailEditKind.checkpoint,
          value: widget.chapter,
          volume: widget.volume,
          target: widget.target!,
        ),
      ),
    );
  }
}
