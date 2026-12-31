import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../theme/tokens.dart';

/// Cards in one or more columns. Each card goes to the column that is shortest so far, with a gap above it.
/// Cards that turn out to have nothing to show (height 0) take no space.
class CardColumns extends MultiChildRenderObjectWidget {
  const CardColumns({super.key, required super.children, this.columns = 1, this.gap = Spacing.md});

  final int columns;
  final double gap;

  @override
  RenderCardColumns createRenderObject(BuildContext context) => RenderCardColumns(columns, gap);

  @override
  void updateRenderObject(BuildContext context, RenderCardColumns renderObject) => renderObject.configure(columns, gap);
}

class CardColumnsParentData extends ContainerBoxParentData<RenderBox> {}

class RenderCardColumns extends RenderBox with ContainerRenderObjectMixin<RenderBox, CardColumnsParentData>, RenderBoxContainerDefaultsMixin<RenderBox, CardColumnsParentData> {
  RenderCardColumns(this._columns, this._gap);

  int _columns;
  double _gap;

  void configure(int columns, double gap) {
    if (columns == _columns && gap == _gap) return;
    _columns = columns;
    _gap = gap;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! CardColumnsParentData) child.parentData = CardColumnsParentData();
  }

  Size _arrange(BoxConstraints constraints, Size Function(RenderBox child, BoxConstraints inner) measure, {bool place = false}) {
    final width = math.max(0.0, (constraints.maxWidth - _gap * (_columns - 1)) / _columns);
    final inner = BoxConstraints.tightFor(width: width);
    final heights = List.filled(_columns, 0.0);
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final size = measure(child, inner);
      var column = 0;
      for (var i = 1; i < _columns; i++) {
        if (heights[i] < heights[column]) column = i;
      }
      final gap = size.height == 0 ? 0.0 : _gap;
      if (place) (child.parentData! as CardColumnsParentData).offset = Offset(column * (width + _gap), heights[column] + gap);
      heights[column] += gap + size.height;
    }
    return constraints.constrain(Size(constraints.maxWidth, heights.reduce(math.max)));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => _arrange(constraints, (child, inner) => child.getDryLayout(inner));

  @override
  void performLayout() => size = _arrange(constraints, (child, inner) => (child..layout(inner, parentUsesSize: true)).size, place: true);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);
}
