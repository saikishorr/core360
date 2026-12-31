import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/knowledge_graph.dart';
import '../../core/domain/snapshot.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../search/search_screen.dart';
import 'knowledge_hub.dart';

/// How notes, learning and work are connected, as a picture that can be moved and zoomed, or as a list.
class GraphScreen extends ConsumerStatefulWidget {
  const GraphScreen({super.key, this.focus});

  final String? focus;

  @override
  ConsumerState<GraphScreen> createState() => _GraphScreenState();
}

class _GraphScreenState extends ConsumerState<GraphScreen> {
  late String? _focus = widget.focus;
  late String? _selected = widget.focus;
  bool _list = false;
  final _view = TransformationController();
  (DataSnapshot, String?)? _built;
  late KnowledgeGraph _graph;
  late Map<String, ({double x, double y})> _places;

  @override
  void dispose() {
    _view.dispose();
    super.dispose();
  }

  void _build(DataSnapshot s) {
    if (_built != null && identical(_built!.$1, s) && _built!.$2 == _focus) return;
    if (_built?.$2 != _focus) _view.value = Matrix4.identity();
    _built = (s, _focus);
    _graph = KnowledgeGraph.build(s, focus: _focus);
    _places = _graph.layout();
    if (!_graph.nodes.containsKey(_selected)) _selected = null;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(_focus == null ? 'Knowledge graph' : 'Connections'), actions: [
          if (_focus != null) IconButton(tooltip: 'Show everything', icon: const Icon(Icons.zoom_out_map_rounded), onPressed: () => setState(() => _focus = null)),
          IconButton(tooltip: _list ? 'Show as picture' : 'Show as list', icon: Icon(_list ? Icons.hub_outlined : Icons.view_list_rounded), onPressed: () => setState(() => _list = !_list)),
        ]),
        body: AsyncBody(
          value: ref.watch(snapshotProvider),
          builder: (s) {
            _build(s);
            if (_graph.nodes.isEmpty || (_focus == null && _graph.edges.isEmpty)) {
              return const EmptyState(
                icon: Icons.hub_outlined,
                title: 'Nothing is connected yet',
                message: 'Write [[Note title]] in a note, or use "Linked records" on a note, project, skill or decision. Connected records appear here.',
              );
            }
            return SafeArea(
              child: Column(children: [
                Expanded(child: _list ? _listView(context) : _picture(context)),
                if (!_list && _selected != null) _panel(context, _graph.nodes[_selected]!),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Text(
                    [
                      '${_graph.nodes.length} records, ${_graph.edges.length} connections',
                      if (_graph.hidden > 0) '${_graph.hidden} less connected ones are not shown',
                      if (_focus == null && _graph.unlinkedNotes > 0) '${_graph.unlinkedNotes} notes without a connection',
                    ].join(' · '),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ]),
            );
          },
        ),
      );

  Widget _picture(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final count = _graph.nodes.length;
        // Room for every record: the picture grows with their number and can be moved around.
        final side = math.sqrt(count) * 92 + 60;
        final size = Size(math.max(box.maxWidth, side), math.max(box.maxHeight, side));
        const margin = 44.0;
        Offset place(String id) => Offset(margin + _places[id]!.x * (size.width - 2 * margin), margin + _places[id]!.y * (size.height - 2 * margin - 24));
        final near = _selected == null ? const <String>{} : _graph.neighbours(_selected!);
        final colors = Theme.of(context).colorScheme;
        final byDegree = _graph.nodes.keys.toList()..sort((a, b) => _graph.neighbours(b).length.compareTo(_graph.neighbours(a).length));
        // Names of all records would overlap in a large graph: the best connected keep theirs.
        final named = {...byDegree.take(count <= 24 ? count : 14), ?_selected, ...near};
        return InteractiveViewer(
          transformationController: _view,
          constrained: false,
          minScale: 0.3,
          maxScale: 3,
          boundaryMargin: const EdgeInsets.all(160),
          child: SizedBox.fromSize(
            size: size,
            child: Stack(children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTap: () => setState(() => _selected = null),
                  child: CustomPaint(
                    painter: _EdgePainter(
                      [for (final e in _graph.edges) (place(e.a), place(e.b), _selected != null && (e.a == _selected || e.b == _selected))],
                      line: context.mutedText.withValues(alpha: _selected == null ? 0.45 : 0.22),
                      strong: colors.primary,
                    ),
                  ),
                ),
              ),
              for (final n in _graph.nodes.values)
                _node(context, n, place(n.id), selected: n.id == _selected, faded: _selected != null && n.id != _selected && !near.contains(n.id), named: named.contains(n.id)),
            ]),
          ),
        );
      });

  Widget _node(BuildContext context, GraphNode n, Offset at, {required bool selected, required bool faded, required bool named}) {
    final colors = Theme.of(context).colorScheme;
    final links = _graph.neighbours(n.id).length;
    final radius = (13 + 2.5 * math.sqrt(links)).clamp(13, 22).toDouble();
    return Positioned(
      left: at.dx - 56,
      top: at.dy - 24,
      width: 112,
      child: Opacity(
        opacity: faded ? 0.35 : 1,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Semantics(
            button: true,
            selected: selected,
            label: '${n.title}, ${n.type.label}, $links connection${links == 1 ? '' : 's'}',
            child: InkResponse(
              excludeFromSemantics: true,
              radius: 24,
              onTap: () => setState(() => _selected = selected ? null : n.id),
              child: SizedBox(
                width: 48,
                height: 48,
                child: Center(
                  child: Container(
                    width: radius * 2,
                    height: radius * 2,
                    decoration: BoxDecoration(
                      color: selected ? colors.primary : colors.surface,
                      shape: BoxShape.circle,
                      border: Border.all(color: selected ? colors.primary : context.mutedText, width: 1.4),
                    ),
                    child: Icon(knowledgeTypeIcon(n.type, n.record), size: radius * 1.05, color: selected ? colors.onPrimary : colors.onSurface),
                  ),
                ),
              ),
            ),
          ),
          if (named)
            ExcludeSemantics(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(color: Theme.of(context).scaffoldBackgroundColor.withValues(alpha: 0.85), borderRadius: BorderRadius.circular(4)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Text(n.title, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: selected ? FontWeight.w700 : null)),
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  Widget _panel(BuildContext context, GraphNode n) {
    final near = [for (final id in _graph.neighbours(n.id)) _graph.nodes[id]!]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(n.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall),
          Text('${n.type.label} · ${near.length} connection${near.length == 1 ? '' : 's'}', style: Theme.of(context).textTheme.bodySmall),
          if (near.isNotEmpty)
            SizedBox(
              height: 56,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final x in near)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ActionChip(
                      avatar: Icon(knowledgeTypeIcon(x.type, x.record), size: 16),
                      label: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 180), child: Text(x.title, overflow: TextOverflow.ellipsis)),
                      onPressed: () => setState(() => _selected = x.id),
                    ),
                  ),
              ]),
            ),
          Wrap(spacing: Spacing.sm, children: [
            FilledButton.tonal(onPressed: () => openRecord(context, n.type, n.record), child: const Text('Open')),
            if (_focus != n.id) TextButton(onPressed: () => setState(() => _focus = n.id), child: const Text('Only its surroundings')),
          ]),
        ]),
      ),
    );
  }

  Widget _listView(BuildContext context) {
    final nodes = _graph.nodes.values.toList()
      ..sort((a, b) {
        final c = _graph.neighbours(b.id).length.compareTo(_graph.neighbours(a.id).length);
        return c != 0 ? c : a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });
    return ListView.builder(
      padding: pagePadding(context),
      itemCount: nodes.length,
      itemBuilder: (context, i) {
        final n = nodes[i];
        final near = [for (final id in _graph.neighbours(n.id)) _graph.nodes[id]!]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
        return ExpansionTile(
          key: PageStorageKey(n.id),
          initiallyExpanded: n.id == _selected,
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(left: 24),
          leading: Icon(knowledgeTypeIcon(n.type, n.record), color: context.accentOf(n.type.module)),
          title: Text(n.title, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text('${n.type.label} · ${near.length} connection${near.length == 1 ? '' : 's'}'),
          children: [
            ListTile(leading: const Icon(Icons.open_in_new_rounded), title: const Text('Open'), onTap: () => openRecord(context, n.type, n.record)),
            for (final x in near) ListTile(leading: Icon(knowledgeTypeIcon(x.type, x.record)), title: Text(x.title), subtitle: Text(x.type.label), onTap: () => openRecord(context, x.type, x.record)),
          ],
        );
      },
    );
  }
}

class _EdgePainter extends CustomPainter {
  _EdgePainter(this.edges, {required this.line, required this.strong});

  final List<(Offset, Offset, bool)> edges;
  final Color line;
  final Color strong;

  @override
  void paint(Canvas canvas, Size size) {
    final thin = Paint()
      ..color = line
      ..strokeWidth = 1.2;
    final thick = Paint()
      ..color = strong
      ..strokeWidth = 2;
    for (final (a, b, on) in edges) {
      if (!on) canvas.drawLine(a, b, thin);
    }
    for (final (a, b, on) in edges) {
      if (on) canvas.drawLine(a, b, thick);
    }
  }

  @override
  bool shouldRepaint(_EdgePainter old) => true;
}
