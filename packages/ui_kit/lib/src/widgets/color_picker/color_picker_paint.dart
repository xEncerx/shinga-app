part of 'color_picker.dart';

enum _ControlKind { sv, hue, alpha }

class _SvProgram {
  static ui.FragmentProgram? program;
  static Future<ui.FragmentProgram>? _loading;

  static Future<ui.FragmentProgram> load() =>
      _loading ??= ui.FragmentProgram.fromAsset('packages/ui_kit/shaders/color_picker_sv.frag')
          .then((value) {
            program = value;
            return value;
          });
}

class _PaintedColorControl extends StatefulWidget {
  const _PaintedColorControl({required this.model, required this.kind, required this.enabled});

  final _PickerModel model;
  final _ControlKind kind;
  final bool enabled;

  @override
  State<_PaintedColorControl> createState() => _PaintedColorControlState();
}

class _PaintedColorControlState extends State<_PaintedColorControl> {
  Offset? _pending;
  int? _frame;
  _ControlBackground? _background;
  late Widget _layers;
  ui.FragmentShader? _shader;

  @override
  void didUpdateWidget(_PaintedColorControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled || widget.model != oldWidget.model) _cancel();
  }

  @override
  void dispose() {
    _cancel();
    _shader?.dispose();
    super.dispose();
  }

  void _cancel() {
    if (_frame != null) SchedulerBinding.instance.cancelFrameCallbackWithId(_frame!);
    _frame = null;
    _pending = null;
  }

  void _queue(Offset position) {
    _pending = position;
    _frame ??= SchedulerBinding.instance.scheduleFrameCallback((_) {
      _frame = null;
      _apply();
    });
  }

  void _finish() {
    if (_frame != null) SchedulerBinding.instance.cancelFrameCallbackWithId(_frame!);
    _frame = null;
    _apply();
  }

  void _apply() {
    final position = _pending;
    _pending = null;
    if (position == null || !widget.enabled) return;
    final rect = _controlRect(context.size ?? Size.zero, widget.kind);
    if (rect.width <= 0 || rect.height <= 0) return;
    final x = ((position.dx - rect.left) / rect.width).clamp(0.0, 1.0);
    final hsv = widget.model.hsv;
    final HSVColor next;
    switch (widget.kind) {
      case _ControlKind.sv:
        final y = ((position.dy - rect.top) / rect.height).clamp(0.0, 1.0);
        next = hsv.withSaturation(x).withValue(1 - y);
      case _ControlKind.hue:
        next = hsv.withHue(x * 360);
      case _ControlKind.alpha:
        next = hsv.withAlpha(x);
    }
    widget.model.setHsv(next);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.kind != _ControlKind.sv) {
      return SizedBox(height: 40, child: _buildPainted(context));
    }
    final program = _SvProgram.program;
    if (program != null) {
      _shader ??= program.fragmentShader();
      return _buildPainted(context);
    }
    return FutureBuilder<ui.FragmentProgram>(
      future: _SvProgram.load(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          Error.throwWithStackTrace(snapshot.error!, snapshot.stackTrace ?? StackTrace.current);
        }
        if (!snapshot.hasData) return const Center(child: SaProgressIndicator());
        _shader ??= snapshot.data!.fragmentShader();
        return _buildPainted(context);
      },
    );
  }

  Widget _buildPainted(BuildContext context) {
    final colors = context.colors;
    final background = _background;
    if (background == null ||
        background.model != widget.model ||
        background.kind != widget.kind ||
        background.shader != _shader ||
        background._checker.dark != colors.surfaceContainerHighest ||
        background._checker.light != colors.surface) {
      _background = _ControlBackground(
        widget.model,
        widget.kind,
        colors.surfaceContainerHighest,
        colors.surface,
        _shader,
      );
      _layers = Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(child: CustomPaint(painter: _background)),
          RepaintBoundary(child: CustomPaint(painter: _ControlMarker(widget.model, widget.kind))),
        ],
      );
    }
    final painted = MouseRegion(
      cursor: widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onPanDown: widget.enabled ? (details) => _queue(details.localPosition) : null,
        onPanStart: widget.enabled ? (details) => _queue(details.localPosition) : null,
        onPanUpdate: widget.enabled ? (details) => _queue(details.localPosition) : null,
        onPanEnd: widget.enabled ? (_) => _finish() : null,
        onPanCancel: widget.enabled ? _finish : null,
        child: _layers,
      ),
    );
    return painted;
  }
}

Rect _controlRect(Size size, _ControlKind kind) => kind == _ControlKind.sv
    ? Rect.fromLTWH(
        10,
        10,
        (size.width - 20).clamp(0.0, double.infinity),
        (size.height - 20).clamp(0.0, double.infinity),
      )
    : Rect.fromLTWH(10, (size.height - 14) / 2, (size.width - 20).clamp(0.0, double.infinity), 14);

class _ControlBackground extends CustomPainter {
  _ControlBackground(this.model, this.kind, Color checkerDark, Color checkerLight, this.shader)
    : _checker = _Checkerboard(checkerDark, checkerLight),
      super(
        repaint: switch (kind) {
          _ControlKind.sv => model.hue,
          _ControlKind.alpha => model.opaque,
          _ControlKind.hue => null,
        },
      );

  final _PickerModel model;
  final _ControlKind kind;
  final ui.FragmentShader? shader;
  final _Checkerboard _checker;
  final _base = Paint();
  Rect? _cachedRect;
  double? _cachedHue;
  Color? _cachedColor;

  static const _rainbow = LinearGradient(
    colors: [
      Color(0xFFFF0000),
      Color(0xFFFFFF00),
      Color(0xFF00FF00),
      Color(0xFF00FFFF),
      Color(0xFF0000FF),
      Color(0xFFFF00FF),
      Color(0xFFFF0000),
    ],
  );

  @override
  void paint(Canvas canvas, Size size) {
    final rect = _controlRect(size, kind);
    if (rect.isEmpty) return;
    final resized = rect != _cachedRect;
    switch (kind) {
      case _ControlKind.sv:
        final shader = this.shader!;
        if (resized) {
          shader
            ..setFloat(0, rect.left)
            ..setFloat(1, rect.top)
            ..setFloat(2, rect.width)
            ..setFloat(3, rect.height);
          _base.shader = shader;
        }
        if (resized || _cachedHue != model.hsv.hue) {
          _cachedHue = model.hsv.hue;
          final hue = HSVColor.fromAHSV(1, model.hsv.hue, 1, 1).toColor();
          shader
            ..setFloat(4, hue.r)
            ..setFloat(5, hue.g)
            ..setFloat(6, hue.b);
        }
      case _ControlKind.hue:
        if (resized) _base.shader = _rainbow.createShader(rect);
      case _ControlKind.alpha:
        final opaque = model.opaque.value;
        if (resized || _cachedColor != opaque) {
          _cachedColor = opaque;
          _base.shader = LinearGradient(
            colors: [
              opaque.withValues(alpha: 0),
              opaque,
            ],
          ).createShader(rect);
        }
    }
    _cachedRect = rect;
    final radius = kind == _ControlKind.sv ? AppRadius.r8 : rect.height / 2;
    canvas
      ..save()
      ..clipRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
    if (kind == _ControlKind.alpha) _checker.paint(canvas, rect);
    canvas
      ..drawRect(rect, _base)
      ..restore();
  }

  @override
  bool shouldRepaint(_ControlBackground oldDelegate) =>
      model != oldDelegate.model ||
      kind != oldDelegate.kind ||
      shader != oldDelegate.shader ||
      _checker.dark != oldDelegate._checker.dark ||
      _checker.light != oldDelegate._checker.light;
}

class _ControlMarker extends CustomPainter {
  _ControlMarker(this.model, this.kind)
    : super(repaint: kind == _ControlKind.hue ? model.hue : model);

  final _PickerModel model;
  final _ControlKind kind;
  final _outer = Paint()
    ..color = const Color(0xCC000000)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 4;
  final _inner = Paint()
    ..color = const Color(0xFFFFFFFF)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2;
  final _fill = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = _controlRect(size, kind);
    if (rect.isEmpty) return;
    final hsv = model.hsv;
    final Offset center;
    switch (kind) {
      case _ControlKind.sv:
        center = Offset(
          rect.left + hsv.saturation * rect.width,
          rect.top + (1 - hsv.value) * rect.height,
        );
      case _ControlKind.hue:
        center = Offset(rect.left + hsv.hue / 360 * rect.width, rect.center.dy);
      case _ControlKind.alpha:
        center = Offset(rect.left + hsv.alpha * rect.width, rect.center.dy);
    }
    if (kind != _ControlKind.sv) {
      _fill.color = kind == _ControlKind.hue
          ? HSVColor.fromAHSV(1, hsv.hue, 1, 1).toColor()
          : model.opaque.value;
      canvas.drawCircle(center, 9, _fill);
    }
    canvas
      ..drawCircle(center, 8, _outer)
      ..drawCircle(center, 8, _inner);
  }

  @override
  bool shouldRepaint(_ControlMarker oldDelegate) =>
      model != oldDelegate.model || kind != oldDelegate.kind;
}

class _ColorPreviewPainter extends CustomPainter {
  _ColorPreviewPainter(this.model, Color borderColor, Color checkerDark, Color checkerLight)
    : _checker = _Checkerboard(checkerDark, checkerLight),
      _border = (Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke),
      super(repaint: model);

  final _PickerModel model;
  final _Checkerboard _checker;
  final _fill = Paint();
  final Paint _border;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final shape = RRect.fromRectAndRadius(rect.deflate(0.5), const Radius.circular(AppRadius.r4));
    canvas
      ..save()
      ..clipRRect(shape);
    _checker.paint(canvas, rect);
    _fill.color = model.color;
    canvas
      ..drawRect(rect, _fill)
      ..restore()
      ..drawRRect(shape, _border);
  }

  @override
  bool shouldRepaint(_ColorPreviewPainter oldDelegate) =>
      model != oldDelegate.model ||
      _border.color != oldDelegate._border.color ||
      _checker.dark != oldDelegate._checker.dark ||
      _checker.light != oldDelegate._checker.light;
}

class _Checkerboard {
  _Checkerboard(this.dark, this.light);

  final Color dark;
  final Color light;
  final _paint = Paint();
  final _squares = Path();
  Rect? _rect;

  void paint(Canvas canvas, Rect rect) {
    if (_rect != rect) {
      _rect = rect;
      _squares.reset();
      const cell = 6.0;
      final rows = (rect.height / cell).ceil();
      final columns = (rect.width / cell).ceil();
      for (var row = 0; row < rows; row++) {
        for (var column = row.isEven ? 0 : 1; column < columns; column += 2) {
          _squares.addRect(
            Rect.fromLTWH(rect.left + column * cell, rect.top + row * cell, cell, cell),
          );
        }
      }
    }
    _paint.color = light;
    canvas.drawRect(rect, _paint);
    _paint.color = dark;
    canvas.drawPath(_squares, _paint);
  }
}
