import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// Shared surface, interaction feedback and visual effects for ui_kit buttons.
///
/// It owns the Material surface, shape clipping, InkWell feedback, the thin
/// top highlight, the soft hover spotlight and the outer shadow used for
/// translucent fills. Buttons own their layout and content.
class SaButtonBase extends StatefulWidget {
  /// Creates a shared button surface.
  const SaButtonBase({
    required this.child,
    required this.shape,
    required this.backgroundColor,
    required this.foregroundColor,
    super.key,
    this.onPressed,
    this.onLongPress,
    this.enabled = true,
    this.width,
    this.height,
    this.constraints,
    this.elevation = 0,
    this.shadowColor = const Color(0xFF000000),
    this.topHighlightColor,
    this.topHighlightHeight = 2.0,
    this.topHighlightWidth = 1.2,
    this.hoverSpotlightOpacity = 0.15,
    this.hoverSpotlightRadius = 50.0,
    this.textStyle,
    this.iconTheme = const IconThemeData(),
    this.focusNode,
    this.autofocus = false,
    this.splashRadius,
    this.enableFeedback = true,
    this.tooltip,
    this.isSelected,
  });

  /// The button content, already laid out by the concrete button.
  final Widget child;

  /// The surface shape, including any border.
  final ShapeBorder shape;

  /// The enabled background color.
  final Color backgroundColor;

  /// The enabled content color.
  final Color foregroundColor;

  /// Called when the button is tapped.
  final VoidCallback? onPressed;

  /// Called when the button is long-pressed.
  final VoidCallback? onLongPress;

  /// Whether the button accepts interaction and shows its highlight/spotlight.
  final bool enabled;

  /// The exact outer width of the button, or null to size to its content.
  ///
  /// [double.infinity] fills the available bounded width.
  final double? width;

  /// The exact outer height of the button, or null to size to its content.
  final double? height;

  /// Optional additional constraints, for example minimum icon button size.
  final BoxConstraints? constraints;

  /// The elevation of an opaque surface, or the strength of the outer shadow
  /// of a translucent surface.
  final double elevation;

  /// The shadow color used when [elevation] is positive.
  final Color shadowColor;

  /// The color of the thin highlight along the top inner edge, or null for no
  /// highlight.
  final Color? topHighlightColor;

  /// How far down from the top edge the highlight fades, in logical pixels.
  final double topHighlightHeight;

  /// The stroke width of the top highlight.
  final double topHighlightWidth;

  /// The opacity of the hover spotlight.
  final double hoverSpotlightOpacity;

  /// The radius of the hover spotlight in logical pixels.
  final double hoverSpotlightRadius;

  /// The label text style; defaults to `AppTextStyle.buttonS`.
  final TextStyle? textStyle;

  /// The base icon theme; its color is replaced by [foregroundColor].
  final IconThemeData iconTheme;

  /// An optional focus node for the button.
  final FocusNode? focusNode;

  /// Whether the button requests focus automatically.
  final bool autofocus;

  /// The splash radius of the ink reaction.
  final double? splashRadius;

  /// Whether the ink reaction provides acoustic and/or haptic feedback.
  final bool enableFeedback;

  /// Optional tooltip text shown over the button.
  final String? tooltip;

  /// Whether the button is selected for semantics.
  final bool? isSelected;

  @override
  State<SaButtonBase> createState() => _SaButtonBaseState();
}

class _SaButtonBaseState extends State<SaButtonBase> {
  final ValueNotifier<Offset?> _spotlight = ValueNotifier<Offset?>(null);

  @override
  void didUpdateWidget(covariant SaButtonBase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _spotlight.value != null) {
      _spotlight.value = null;
    }
  }

  @override
  void dispose() {
    _spotlight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textDirection = Directionality.maybeOf(context);
    final foreground = widget.foregroundColor;
    final elevation = widget.enabled ? widget.elevation : 0.0;
    final translucent = elevation > 0 && widget.backgroundColor.a < 0.999;

    final overlay = CustomPaint(
      painter: _SaButtonOverlayPainter(
        shape: widget.shape,
        spotlight: _spotlight,
        spotlightColor: foreground,
        spotlightOpacity: widget.enabled ? widget.hoverSpotlightOpacity : 0,
        spotlightRadius: widget.hoverSpotlightRadius,
        highlightColor: widget.enabled ? widget.topHighlightColor : null,
        highlightHeight: widget.topHighlightHeight,
        highlightWidth: widget.topHighlightWidth,
        textDirection: textDirection,
      ),
    );

    final surface = Material(
      color: widget.backgroundColor,
      elevation: translucent ? 0 : elevation,
      shadowColor: widget.shadowColor,
      shape: widget.shape,
      clipBehavior: Clip.antiAlias,
      child: Stack(
        // Passthrough keeps the ink response and content aligned with the
        // surface under tight constraints (for example Column(stretch)), while
        // still allowing intrinsic sizing under loose constraints.
        fit: StackFit.passthrough,
        children: <Widget>[
          Positioned.fill(
            child: IgnorePointer(child: overlay),
          ),
          InkWell(
            onTap: widget.enabled ? widget.onPressed : null,
            onLongPress: widget.enabled ? widget.onLongPress : null,
            focusNode: widget.focusNode,
            autofocus: widget.autofocus,
            focusColor: foreground.focusColor(),
            splashColor: foreground.splashColor(),
            highlightColor: foreground.highlightColor(),
            hoverColor: foreground.hoverColor(),
            radius: widget.splashRadius,
            enableFeedback: widget.enableFeedback,
            mouseCursor: widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
            child: _buildContent(foreground),
          ),
        ],
      ),
    );

    final shadedSurface = translucent
        ? CustomPaint(
            painter: _SaButtonOuterShadowPainter(
              shape: widget.shape,
              elevation: elevation,
              shadowColor: widget.shadowColor,
              textDirection: textDirection,
            ),
            child: surface,
          )
        : surface;

    final hoverable = MouseRegion(
      onEnter: widget.enabled ? (event) => _spotlight.value = event.localPosition : null,
      onHover: widget.enabled ? (event) => _spotlight.value = event.localPosition : null,
      onExit: widget.enabled ? (_) => _spotlight.value = null : null,
      child: shadedSurface,
    );

    final semantic = Semantics(
      button: true,
      enabled: widget.enabled,
      selected: widget.isSelected,
      child: hoverable,
    );

    final message = widget.tooltip;
    return message == null ? semantic : Tooltip(message: message, child: semantic);
  }

  Widget _buildContent(Color foreground) {
    Widget content = DefaultTextStyle(
      style: (widget.textStyle ?? AppTextStyle.buttonS).copyWith(
        color: foreground,
      ),
      child: IconTheme(
        data: widget.iconTheme.copyWith(color: foreground),
        child: widget.child,
      ),
    );

    final constraints = widget.constraints;
    if (constraints != null) {
      content = ConstrainedBox(constraints: constraints, child: content);
    }

    final width = widget.width;
    final height = widget.height;
    if (width != null || height != null) {
      content = SizedBox(width: width, height: height, child: content);
    }

    return content;
  }
}

class _SaButtonOverlayPainter extends CustomPainter {
  _SaButtonOverlayPainter({
    required this.shape,
    required this.spotlight,
    required this.spotlightColor,
    required this.spotlightOpacity,
    required this.spotlightRadius,
    required this.highlightColor,
    required this.highlightHeight,
    required this.highlightWidth,
    required this.textDirection,
  }) : super(repaint: spotlight);

  final ShapeBorder shape;
  final ValueListenable<Offset?> spotlight;
  final Color spotlightColor;
  final double spotlightOpacity;
  final double spotlightRadius;
  final Color? highlightColor;
  final double highlightHeight;
  final double highlightWidth;
  final TextDirection? textDirection;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) {
      return;
    }
    final rect = Offset.zero & size;
    final surface = shape.getOuterPath(rect, textDirection: textDirection);

    final center = spotlight.value;
    if (center != null && spotlightRadius > 0 && spotlightOpacity > 0) {
      final color = spotlightColor;
      final shader = RadialGradient(
        colors: <Color>[
          color.withValues(alpha: color.a * spotlightOpacity),
          color.withValues(alpha: color.a * spotlightOpacity * 0.35),
          color.withValues(alpha: 0),
        ],
        stops: const <double>[0, 0.55, 1],
      ).createShader(Rect.fromCircle(center: center, radius: spotlightRadius));
      canvas
        ..save()
        ..clipPath(surface)
        ..drawCircle(center, spotlightRadius, Paint()..shader = shader)
        ..restore();
    }

    final highlight = highlightColor;
    if (highlight == null) {
      return;
    }
    final inner = rect.deflate(1.1);
    if (inner.width <= 0 || inner.height <= 0) {
      return;
    }
    final innerPath = shape.getOuterPath(inner, textDirection: textDirection);
    final band = Rect.fromLTWH(rect.left, rect.top, rect.width, highlightHeight);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = highlightWidth
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[
          highlight,
          highlight.withValues(alpha: highlight.a * 0.35),
          highlight.withValues(alpha: 0),
        ],
        stops: const <double>[0, 0.55, 1],
      ).createShader(band);
    canvas
      ..save()
      ..clipPath(surface)
      ..clipRect(band)
      ..drawPath(innerPath, paint)
      ..restore();
  }

  @override
  bool shouldRepaint(_SaButtonOverlayPainter oldDelegate) =>
      oldDelegate.shape != shape ||
      oldDelegate.spotlightColor != spotlightColor ||
      oldDelegate.spotlightOpacity != spotlightOpacity ||
      oldDelegate.spotlightRadius != spotlightRadius ||
      oldDelegate.highlightColor != highlightColor ||
      oldDelegate.highlightHeight != highlightHeight ||
      oldDelegate.highlightWidth != highlightWidth ||
      oldDelegate.textDirection != textDirection;
}

class _SaButtonOuterShadowPainter extends CustomPainter {
  _SaButtonOuterShadowPainter({
    required this.shape,
    required this.elevation,
    required this.shadowColor,
    required this.textDirection,
  });

  final ShapeBorder shape;
  final double elevation;
  final Color shadowColor;
  final TextDirection? textDirection;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || elevation <= 0) {
      return;
    }
    final rect = Offset.zero & size;
    final surface = shape.getOuterPath(rect, textDirection: textDirection);
    final sigma = elevation * 1.6;
    final shadowSurface = surface.shift(Offset(0, elevation * 0.5));
    final bounds = shadowSurface.getBounds().inflate(sigma * 3 + 2);
    final outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(bounds)
      ..addPath(surface, Offset.zero);
    final opacity = (0.10 + elevation * 0.035).clamp(0.10, 0.30);
    final color = shadowColor.withValues(alpha: shadowColor.a * opacity);
    canvas
      ..save()
      ..clipPath(outside)
      ..drawPath(
        shadowSurface,
        Paint()
          ..color = color
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_SaButtonOuterShadowPainter oldDelegate) =>
      oldDelegate.shape != shape ||
      oldDelegate.elevation != elevation ||
      oldDelegate.shadowColor != shadowColor ||
      oldDelegate.textDirection != textDirection;
}
