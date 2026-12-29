import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// Line-limited text with a persistent action below overflowing content.
class SaExpandableText extends StatefulWidget {
  /// Displays plain text, optionally fading its last preview line.
  const SaExpandableText(
    String text, {
    required this.expandLabel,
    required this.collapseLabel,
    this.collapsedLines = 3,
    this.fade = false,
    this.style,
    super.key,
  }) : assert(collapsedLines > 0, 'Preview must contain at least one line.'),
       _text = text,
       _span = null;

  /// Displays styled spans with the same line and selection behavior.
  const SaExpandableText.rich(
    TextSpan span, {
    required this.expandLabel,
    required this.collapseLabel,
    this.collapsedLines = 3,
    this.fade = false,
    this.style,
    super.key,
  }) : assert(collapsedLines > 0, 'Preview must contain at least one line.'),
       _text = null,
       _span = span;

  final String? _text;
  final TextSpan? _span;

  /// Maximum preview lines before offering expansion.
  final int collapsedLines;

  /// Fade instead of ellipsis when at least three lines are visible.
  final bool fade;

  /// Accessible action for showing all lines.
  final String expandLabel;

  /// Accessible action for restoring the preview.
  final String collapseLabel;

  /// Base typography for both states.
  final TextStyle? style;

  @override
  State<SaExpandableText> createState() => _SaExpandableTextState();
}

class _SaExpandableTextState extends State<SaExpandableText> {
  bool _expanded = false;
  List<PlaceholderDimensions>? _dimensions;

  void _reportDimensions(List<PlaceholderDimensions> dimensions) {
    if (!mounted || listEquals(_dimensions, dimensions)) return;
    setState(() => _dimensions = dimensions);
  }

  @override
  void didUpdateWidget(SaExpandableText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget._text != oldWidget._text || widget._span != oldWidget._span) {
      _expanded = false;
      _dimensions = null;
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final defaults = DefaultTextStyle.of(context);
      var style = defaults.style.merge(widget.style ?? AppTextStyle.bodyMedium);
      if (MediaQuery.boldTextOf(context)) {
        style = style.merge(const TextStyle(fontWeight: FontWeight.bold));
      }
      final span = widget._span ?? TextSpan(text: widget._text);
      final scaler = MediaQuery.textScalerOf(context);
      final styled = TextSpan(style: style, children: [span]);
      final inline =
          widget._span != null && !span.visitChildren((child) => child is! PlaceholderSpan);
      final behavior = defaults.textHeightBehavior ?? DefaultTextHeightBehavior.maybeOf(context);
      final fade = widget.fade && widget.collapsedLines >= 3;
      final overflow = fade ? TextOverflow.clip : TextOverflow.ellipsis;
      Widget paragraph({int? limit}) => inline
          ? _InlineText(
              text: styled,
              textScaler: scaler,
              textHeightBehavior: behavior,
              selectionRegistrar: SelectionContainer.maybeOf(context),
              selectionColor:
                  DefaultSelectionStyle.of(context).selectionColor ??
                  DefaultSelectionStyle.defaultColor,
              maxLines: limit,
              overflow: limit == null ? TextOverflow.clip : overflow,
              onDimensions: _reportDimensions,
            )
          : Text.rich(
              span,
              style: style,
              maxLines: limit,
              overflow: limit == null ? TextOverflow.clip : overflow,
            );

      double previewHeight = 0;
      double lastHeight = 0;
      var overflowing = false;
      if (!inline || _dimensions != null) {
        final painter = TextPainter(
          text: styled,
          textDirection: Directionality.of(context),
          textScaler: scaler,
          textHeightBehavior: behavior,
          locale: Localizations.maybeLocaleOf(context),
          maxLines: widget.collapsedLines,
          ellipsis: fade ? null : '\u2026',
        );
        try {
          if (inline) painter.setPlaceholderDimensions(_dimensions);
          painter.layout(maxWidth: constraints.maxWidth);
          overflowing = painter.didExceedMaxLines;
          if (!overflowing && !inline) return paragraph();
          previewHeight = painter.height;
          if (fade && overflowing) lastHeight = painter.computeLineMetrics().last.height;
        } finally {
          painter.dispose();
        }
      }
      final duration = AppMotion.feedback(context);
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: fade ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: constraints.hasBoundedWidth ? double.infinity : null,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: _expanded ? 1 : 0),
              duration: duration,
              curve: AppMotion.curve,
              child: paragraph(),
              builder: (context, progress, full) {
                if (progress == 1) return full!;
                Widget content;
                if (progress == 0) {
                  content = paragraph(limit: widget.collapsedLines);
                } else {
                  // The clip encloses both terms of the interpolated height. The
                  // full paragraph remains laid out at its final width throughout.
                  content = ClipRect(
                    child: Padding(
                      padding: EdgeInsets.only(bottom: previewHeight * (1 - progress)),
                      child: Align(
                        alignment: AlignmentDirectional.topStart,
                        heightFactor: progress,
                        child: full,
                      ),
                    ),
                  );
                }
                if (!fade || !overflowing) return content;
                return ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (bounds) =>
                      LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.white,
                          Colors.white.withValues(alpha: progress),
                        ],
                      ).createShader(
                        Rect.fromLTWH(0, bounds.bottom - lastHeight, bounds.width, lastHeight),
                      ),
                  child: content,
                );
              },
            ),
          ),
          if (overflowing)
            SelectionContainer.disabled(
              child: Semantics(
                expanded: _expanded,
                child: SaButton.text(
                  onPressed: () => setState(() => _expanded = !_expanded),
                  icon: _expanded ? AppIcons.collapse : AppIcons.expand,
                  iconAlignment: SaIconAlignment.end,
                  label: SaText(_expanded ? widget.collapseLabel : widget.expandLabel),
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// Measure placeholders in their actual paragraph, including baseline and
/// text scaling. No offstage copy of an interactive widget is mounted.
class _InlineText extends RichText {
  _InlineText({
    required super.text,
    required super.textScaler,
    required super.textHeightBehavior,
    required super.selectionRegistrar,
    required super.selectionColor,
    required super.maxLines,
    required super.overflow,
    required this.onDimensions,
  });

  final ValueChanged<List<PlaceholderDimensions>> onDimensions;

  @override
  _InlineParagraph createRenderObject(BuildContext context) {
    final paragraph = _InlineParagraph(
      text,
      textDirection: Directionality.of(context),
      onDimensions: onDimensions,
    );
    super.updateRenderObject(context, paragraph);
    return paragraph;
  }

  @override
  void updateRenderObject(BuildContext context, covariant _InlineParagraph renderObject) {
    super.updateRenderObject(context, renderObject);
    renderObject.onDimensions = onDimensions;
  }
}

class _InlineParagraph extends RenderParagraph {
  _InlineParagraph(super.text, {required super.textDirection, required this.onDimensions});

  ValueChanged<List<PlaceholderDimensions>> onDimensions;

  @override
  void performLayout() {
    super.performLayout();
    final dimensions = layoutInlineChildren(
      constraints.maxWidth,
      (child, _) => child.size,
      ChildLayoutHelper.getBaseline,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (attached) onDimensions(dimensions);
    });
  }
}
