part of 'color_picker.dart';

const double _pickerWidth = 352;
const double _svMaximumHeight = 220;

class _PickerParentData extends ContainerBoxParentData<RenderBox>;

// Measures the editors first, then gives the SV field the remaining height.
// A render layout avoids both speculative LayoutBuilder calls from AlertDialog's
// intrinsic sizing and guessed text heights that break under system text scaling.
class _PickerLayout extends MultiChildRenderObjectWidget {
  _PickerLayout({required Widget field, required Widget controls})
    : super(children: [field, controls]);

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderPickerLayout();
}

class _RenderPickerLayout extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, ContainerBoxParentData<RenderBox>>,
        RenderBoxContainerDefaultsMixin<RenderBox, ContainerBoxParentData<RenderBox>> {
  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! ContainerBoxParentData<RenderBox>) {
      child.parentData = _PickerParentData();
    }
  }

  double _width(BoxConstraints constraints) =>
      constraints.hasBoundedWidth ? constraints.maxWidth : constraints.constrainWidth(_pickerWidth);

  double _fieldHeight(double width, double remaining) =>
      (width / 1.5).clamp(0.0, remaining.clamp(0.0, _svMaximumHeight));

  @override
  double computeMinIntrinsicWidth(double height) => lastChild!.getMinIntrinsicWidth(height);

  @override
  double computeMaxIntrinsicWidth(double height) => _pickerWidth;

  @override
  double computeMinIntrinsicHeight(double width) => lastChild!.getMinIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _fieldHeight(width.isFinite ? width : _pickerWidth, _svMaximumHeight) +
      AppSpacing.s12 +
      lastChild!.getMaxIntrinsicHeight(width);

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final width = _width(constraints);
    final controls = lastChild!.getDryLayout(
      BoxConstraints(
        minWidth: width,
        maxWidth: width,
        maxHeight: constraints.maxHeight,
      ),
    );
    final height = _fieldHeight(width, constraints.maxHeight - controls.height - AppSpacing.s12);
    return constraints.constrain(
      Size(width, controls.height + (height > 0 ? height + AppSpacing.s12 : 0)),
    );
  }

  @override
  void performLayout() {
    final width = _width(constraints);
    final controls = lastChild!
      ..layout(
        BoxConstraints(
          minWidth: width,
          maxWidth: width,
          maxHeight: constraints.maxHeight,
        ),
        parentUsesSize: true,
      );
    final height = _fieldHeight(
      width,
      constraints.maxHeight - controls.size.height - AppSpacing.s12,
    );
    final field = firstChild!..layout(BoxConstraints.tightFor(width: width, height: height));
    size = constraints.constrain(
      Size(width, controls.size.height + (height > 0 ? height + AppSpacing.s12 : 0)),
    );
    (field.parentData! as ContainerBoxParentData<RenderBox>).offset = Offset.zero;
    (controls.parentData! as ContainerBoxParentData<RenderBox>).offset = Offset(
      0,
      size.height - controls.size.height,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
