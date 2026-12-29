import 'package:flutter_md/flutter_md.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// Renders Markdown in the surrounding scroll and application typography.
class SaMarkdown extends StatefulWidget {
  /// Creates non-navigating Markdown content without external image loading.
  const SaMarkdown({required this.text, super.key});

  /// Complete raw Markdown source.
  final String text;

  @override
  State<SaMarkdown> createState() => _SaMarkdownState();
}

class _SaMarkdownState extends State<SaMarkdown> {
  late Markdown _markdown;

  @override
  void initState() {
    super.initState();
    _markdown = Markdown.fromString(widget.text);
  }

  @override
  void didUpdateWidget(covariant SaMarkdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) _markdown = Markdown.fromString(widget.text);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return MarkdownWidget(
      markdown: _markdown,
      theme: MarkdownThemeData(
        textStyle: AppTextStyle.bodyMedium.copyWith(color: colors.onSurface),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        h1Style: AppTextStyle.headlineSmall.copyWith(color: colors.onSurface),
        h2Style: AppTextStyle.titleLarge.copyWith(color: colors.onSurface),
        h3Style: AppTextStyle.titleMedium.copyWith(color: colors.onSurface),
        h4Style: AppTextStyle.titleSmall.copyWith(color: colors.onSurface),
        h5Style: AppTextStyle.labelMedium.copyWith(color: colors.onSurface),
        h6Style: AppTextStyle.labelMedium.copyWith(color: colors.onSurfaceVariant),
        quoteStyle: AppTextStyle.bodyMedium.copyWith(color: colors.onSurfaceVariant),
        linkColor: colors.onSurface,
        linkStyle: AppTextStyle.bodyMedium,
        surfaceColor: colors.surfaceContainerHigh,
        highlightBackgroundColor: colors.secondaryContainer,
        monospaceBackgroundColor: colors.surfaceContainerHigh,
        dividerColor: colors.outlineVariant,
      ),
    );
  }
}
