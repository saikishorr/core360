import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../domain/architecture.dart';
import '../theme/tokens.dart';

IconData diagramNodeIcon(String kind) => switch (kind) {
      'client' => Icons.computer_rounded,
      'database' => Icons.storage_rounded,
      'cache' => Icons.bolt_rounded,
      'queue' => Icons.queue_rounded,
      'storage' => Icons.inventory_2_outlined,
      'network' => Icons.lan_outlined,
      'external' => Icons.public_rounded,
      _ => Icons.widgets_outlined,
    };

/// One drawn connection. [points] run from its start to its end.
typedef DiagramPath = ({List<Offset> points, String? label, Offset labelAt});

/// Places the components of a diagram in rows and leads long connections around the components between them.
final class DiagramGeometry {
  DiagramGeometry._(this.size, this.nodes, this.paths);

  final Size size;
  final Map<String, Rect> nodes;
  final List<DiagramPath> paths;

  static const nodeWidth = 132.0;
  static const _gapX = 28.0;
  static const _lane = 26.0;
  static const _margin = 20.0;

  factory DiagramGeometry.of(Diagram d, {double nodeHeight = 56, double gapY = 58}) {
    final places = d.layout();
    final rowCount = places.values.fold(0, (m, p) => math.max(m, p.layer + 1));
    // Every row holds component ids and, for connections that pass through it, lane ids.
    final rows = List.generate(rowCount, (_) => <String>[]);
    for (final e in places.entries) {
      rows[e.value.layer].add(e.key);
    }
    final up = <String, List<String>>{}, down = <String, List<String>>{};
    final chains = <List<String>>[];
    for (final (i, e) in d.edges.indexed) {
      final flip = places[e.from]!.layer > places[e.to]!.layer;
      final (top, bottom) = flip ? (e.to, e.from) : (e.from, e.to);
      final chain = [top];
      for (var row = places[top]!.layer + 1; row < places[bottom]!.layer; row++) {
        final lane = '\u0000$i/$row';
        rows[row].add(lane);
        chain.add(lane);
      }
      chain.add(bottom);
      if (places[top]!.layer != places[bottom]!.layer) {
        for (var k = 0; k + 1 < chain.length; k++) {
          (down[chain[k]] ??= []).add(chain[k + 1]);
          (up[chain[k + 1]] ??= []).add(chain[k]);
        }
      }
      chains.add(flip ? chain.reversed.toList() : chain);
    }

    bool isLane(String id) => id.startsWith('\u0000');
    double width(String id) => isLane(id) ? _lane : nodeWidth;
    final x = <String, double>{};
    void place(List<String> row) {
      final total = row.fold(0.0, (a, id) => a + width(id)) + _gapX * (row.length - 1);
      var at = -total / 2;
      for (final id in row) {
        x[id] = at + width(id) / 2;
        at += width(id) + _gapX;
      }
    }

    rows.forEach(place);
    // Order every row by where its neighbours are, down and up again, so that few connections cross.
    for (var pass = 0; pass < 6; pass++) {
      final downwards = pass.isEven;
      final near = downwards ? up : down;
      for (final row in downwards ? rows : rows.reversed) {
        final wish = {for (final id in row) id: (near[id] ?? const []).isEmpty ? x[id]! : near[id]!.fold(0.0, (a, n) => a + x[n]!) / near[id]!.length};
        final before = [...row];
        row.sort((a, b) => wish[a] != wish[b] ? wish[a]!.compareTo(wish[b]!) : before.indexOf(a).compareTo(before.indexOf(b)));
        place(row);
      }
    }

    final left = [for (final id in x.keys) x[id]! - width(id) / 2].fold(0.0, math.min);
    final right = [for (final id in x.keys) x[id]! + width(id) / 2].fold(0.0, math.max);
    double cx(String id) => x[id]! - left + _margin;
    double top(int row) => _margin + row * (nodeHeight + gapY);
    final rowOf = {for (final (i, row) in rows.indexed) for (final id in row) id: i};
    final nodes = {for (final id in d.nodes.keys) id: Rect.fromLTWH(cx(id) - nodeWidth / 2, top(rowOf[id]!), nodeWidth, nodeHeight)};

    // Connections leave and reach a component at points of their own, ordered by where they lead, so they do not lie on each other.
    final ports = <(String, bool), List<(double, int)>>{};
    for (final (i, e) in d.edges.indexed) {
      if (e.from == e.to || (rowOf[e.from] == rowOf[e.to] && (rows[rowOf[e.from]!].indexOf(e.from) - rows[rowOf[e.from]!].indexOf(e.to)).abs() == 1)) continue;
      final chain = chains[i], below = rowOf[e.from]! <= rowOf[e.to]!;
      final sameRow = rowOf[e.from] == rowOf[e.to];
      (ports[(e.from, below)] ??= []).add((x[chain[1]]!, i));
      (ports[(e.to, sameRow || !below)] ??= []).add((x[chain[chain.length - 2]]!, i));
    }
    for (final list in ports.values) {
      list.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
    }
    Offset port(String id, bool below, int edge) {
      final list = ports[(id, below)]!, r = nodes[id]!;
      final step = list.length < 2 ? 0.0 : math.min(34.0, (nodeWidth - 40) / (list.length - 1));
      return (below ? r.bottomCenter : r.topCenter) + Offset((list.indexWhere((p) => p.$2 == edge) - (list.length - 1) / 2) * step, 0);
    }

    final taken = <Rect>[...nodes.values];
    final paths = <DiagramPath>[];
    for (final (i, e) in d.edges.indexed) {
      final from = nodes[e.from]!, to = nodes[e.to]!;
      late final List<Offset> points;
      if (e.from == e.to) {
        points = [from.centerRight + const Offset(0, -10), from.centerRight + const Offset(20, -10), from.centerRight + const Offset(20, 10), from.centerRight + const Offset(0, 10)];
      } else if (ports[(e.from, rowOf[e.from]! <= rowOf[e.to]!)]?.any((p) => p.$2 == i) != true) {
        // Neighbours in one row; request and response lie above each other.
        final toRight = to.center.dx > from.center.dx, dy = d.edges.any((o) => o.from == e.to && o.to == e.from) ? (toRight ? -8.0 : 8.0) : 0.0;
        points = [Offset(toRight ? from.right : from.left, from.center.dy + dy), Offset(toRight ? to.left : to.right, to.center.dy + dy)];
      } else if (rowOf[e.from] == rowOf[e.to]) {
        final a = port(e.from, true, i), b = port(e.to, true, i);
        points = [a, a + Offset(0, gapY * 0.35), b + Offset(0, gapY * 0.35), b];
      } else {
        final downwards = rowOf[e.from]! < rowOf[e.to]!;
        points = [
          port(e.from, downwards, i),
          for (final lane in chains[i].skip(1).take(chains[i].length - 2)) ...[
            // Through the row in a straight line, between its components.
            Offset(cx(lane), top(rowOf[lane]!) + (downwards ? 0 : nodeHeight)),
            Offset(cx(lane), top(rowOf[lane]!) + (downwards ? nodeHeight : 0)),
          ],
          port(e.to, !downwards, i),
        ];
      }
      // The first free place along the connection, starting in the middle of its first part.
      Offset? free;
      if (e.label != null) {
        final width = math.min(126.0, e.label!.length * 6.4 + 8);
        for (var k = 0; k + 1 < points.length && free == null; k++) {
          for (final t in const [0.5, 0.35, 0.65, 0.22, 0.78]) {
            final at = Offset.lerp(points[k], points[k + 1], t)!;
            final box = Rect.fromCenter(center: at, width: width, height: 16);
            if (taken.any((r) => r.overlaps(box))) continue;
            taken.add(box);
            free = at;
            break;
          }
        }
      }
      paths.add((points: points, label: e.label, labelAt: free ?? Offset.lerp(points[0], points[1], 0.5)!));
    }
    final loop = d.edges.any((e) => e.from == e.to) ? 24.0 : 0.0;
    final sideways = d.edges.any((e) => e.from != e.to && rowOf[e.from] == rowOf[e.to] && rowOf[e.from] == rowCount - 1) ? gapY * 0.35 : 0.0;
    return DiagramGeometry._(Size(right - left + 2 * _margin + loop, 2 * _margin + rowCount * nodeHeight + math.max(0, rowCount - 1) * gapY + sideways), nodes, paths);
  }
}

/// Draws a diagram that is written as text. It can be moved and zoomed; screen readers get it in words.
class DiagramView extends StatefulWidget {
  const DiagramView(this.source, {super.key, this.height = 320});

  final String source;

  /// Height of the visible part; null fills the available space.
  final double? height;

  @override
  State<DiagramView> createState() => _DiagramViewState();
}

class _DiagramViewState extends State<DiagramView> {
  final _view = TransformationController();
  (String, double)? _built;
  late Diagram _diagram;
  late DiagramGeometry _geometry;
  Size? _fitted;

  @override
  void dispose() {
    _view.dispose();
    super.dispose();
  }

  void _fit(Size box) {
    _fitted = box;
    final scale = math.min(1.0, math.min(box.width / _geometry.size.width, box.height / _geometry.size.height)).clamp(0.25, 1.0);
    _view.value = Matrix4.identity()
      ..translateByDouble(math.max(0, (box.width - _geometry.size.width * scale) / 2), math.max(0, (box.height - _geometry.size.height * scale) / 2), 0, 1)
      ..scaleByDouble(scale, scale, scale, 1);
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6) * 56;
    if (_built != (widget.source, height)) {
      _built = (widget.source, height);
      _diagram = Diagram.parse(widget.source);
      _geometry = DiagramGeometry.of(_diagram, nodeHeight: height);
      _fitted = null;
    }
    if (_diagram.nodes.isEmpty) return Text('Describe at least one component, e.g. "web -> api".', style: Theme.of(context).textTheme.bodySmall);
    final colors = Theme.of(context).colorScheme;
    final label = Theme.of(context).textTheme.labelSmall!;
    final canvas = Semantics(
      container: true,
      label: 'Diagram. ${_diagram.describe()}',
      child: ExcludeSemantics(
        child: LayoutBuilder(builder: (context, box) {
          final size = Size(box.maxWidth, box.maxHeight);
          if (_fitted != size) _fit(size);
          return ClipRect(
            child: InteractiveViewer(
              transformationController: _view,
              constrained: false,
              minScale: 0.25,
              maxScale: 3,
              boundaryMargin: EdgeInsets.symmetric(horizontal: size.width / 2, vertical: size.height / 2),
              child: SizedBox.fromSize(
                size: _geometry.size,
                child: Stack(children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _PathPainter(_geometry.paths, line: context.mutedText, text: label.copyWith(color: colors.onSurface), ground: colors.surface, direction: Directionality.of(context), scaler: MediaQuery.textScalerOf(context)),
                    ),
                  ),
                  for (final n in _diagram.nodes.values)
                    Positioned.fromRect(
                      rect: _geometry.nodes[n.id]!,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(n.kind == 'client' || n.kind == 'external' ? 28 : 8),
                          border: Border.all(color: context.mutedText, width: 1.2),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          child: Row(children: [
                            Icon(diagramNodeIcon(n.kind), size: 18, color: context.accentOf(AppModule.dev)),
                            const SizedBox(width: 6),
                            Expanded(child: Text(n.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: label.copyWith(color: colors.onSurface, fontWeight: FontWeight.w600))),
                          ]),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
          );
        }),
      ),
    );
    final frame = DecoratedBox(
      decoration: BoxDecoration(color: colors.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: context.borderColor)),
      child: Stack(children: [
        Positioned.fill(child: canvas),
        Positioned(right: 0, bottom: 0, child: IconButton(tooltip: 'Fit to view', icon: const Icon(Icons.fit_screen_rounded, size: 20), onPressed: () => setState(() => _fitted = null))),
      ]),
    );
    return widget.height == null ? SizedBox.expand(child: frame) : SizedBox(height: math.min(widget.height!, _geometry.size.height + 40), child: frame);
  }
}

class _PathPainter extends CustomPainter {
  _PathPainter(this.paths, {required this.line, required this.text, required this.ground, required this.direction, required this.scaler});

  final List<DiagramPath> paths;
  final Color line;
  final TextStyle text;
  final Color ground;
  final TextDirection direction;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = line
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = line;
    for (final p in paths) {
      final path = Path()..moveTo(p.points.first.dx, p.points.first.dy);
      for (final o in p.points.skip(1)) {
        path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(path, stroke);
      final end = p.points.last, d = end - p.points[p.points.length - 2];
      if (d.distance > 0) {
        final u = d / d.distance, n = Offset(-u.dy, u.dx);
        final base = end - u * 9;
        canvas.drawPath(
          Path()
            ..moveTo(end.dx, end.dy)
            ..lineTo(base.dx + n.dx * 4.5, base.dy + n.dy * 4.5)
            ..lineTo(base.dx - n.dx * 4.5, base.dy - n.dy * 4.5)
            ..close(),
          fill,
        );
      }
    }
    // Labels last, so that no line runs through them.
    for (final p in paths.where((p) => p.label != null)) {
      final t = TextPainter(text: TextSpan(text: p.label, style: text), textDirection: direction, textScaler: scaler, maxLines: 1, ellipsis: '…')..layout(maxWidth: 120);
      final box = Rect.fromCenter(center: p.labelAt, width: t.width + 6, height: t.height + 2);
      canvas.drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(3)), Paint()..color = ground);
      t.paint(canvas, box.topLeft + const Offset(3, 1));
      t.dispose();
    }
  }

  @override
  bool shouldRepaint(_PathPainter old) => old.paths != paths || old.line != line || old.text != text;
}
