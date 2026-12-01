import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Shared loading and error presentation for title detail screens.
sealed class TitleDetailPlaceholder extends StatelessWidget {
  const TitleDetailPlaceholder._({super.key});

  /// Displays the standard title-detail loading state.
  const factory TitleDetailPlaceholder.loading({Key? key}) = _TitleDetailLoading;

  /// Displays a localized error and retry action.
  const factory TitleDetailPlaceholder.error({
    required String title,
    required String retryLabel,
    required VoidCallback onRetry,
    String? description,
    Key? key,
  }) = _TitleDetailError;

  Widget _content(BuildContext context);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(leading: SaBackButton(onPressed: () => Navigator.of(context).maybePop())),
    body: SafeArea(child: Center(child: _content(context))),
  );
}

final class _TitleDetailLoading extends TitleDetailPlaceholder {
  const _TitleDetailLoading({super.key}) : super._();

  @override
  Widget _content(BuildContext context) {
    final t = Translations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpacing.m,
      children: [
        const SizedBox(width: 160, child: SaProgressIndicator()),
        SaText(t.common.loading, style: AppTextStyle.body),
      ],
    );
  }
}

final class _TitleDetailError extends TitleDetailPlaceholder {
  const _TitleDetailError({
    required this.title,
    required this.retryLabel,
    required this.onRetry,
    this.description,
    super.key,
  }) : super._();

  final String title;
  final String? description;
  final String retryLabel;
  final VoidCallback onRetry;

  @override
  Widget _content(BuildContext context) => SaStateMessage.error(
    title: title,
    description: description,
    buttonText: retryLabel,
    onPressed: onRetry,
  );
}
