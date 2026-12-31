import 'dart:math' as math;

const diagramKinds = ['system', 'deployment', 'network', 'database', 'dataFlow', 'cloud', 'requestLifecycle', 'authFlow', 'other'];
const diagramKindLabels = {'dataFlow': 'Data flow', 'cloud': 'Cloud (AWS)', 'requestLifecycle': 'Request and response', 'authFlow': 'Authentication'};

/// Component types a node can have. Anything else is drawn as a service.
const nodeKinds = ['client', 'service', 'database', 'cache', 'queue', 'storage', 'network', 'external'];

const diagramTemplates = {
  'system': 'user [client]: Browser\nweb: Web app\napi: API\ndb [database]: Database\ncache [cache]: Cache\nuser -> web: HTTPS\nweb -> api: REST\napi -> db: SQL\napi -> cache',
  'deployment': 'repo [external]: Git repository\nci: Build pipeline\nregistry [storage]: Artifacts\nserver: Production server\nrepo -> ci: push\nci -> registry: publish\nregistry -> server: deploy',
  'network': 'internet [external]: Internet\nlb [network]: Load balancer\npublic [network]: Public subnet\nprivate [network]: Private subnet\ndb [database]: Database\ninternet -> lb: 443\nlb -> public\npublic -> private\nprivate -> db: 5432',
  'database': 'users [database]: users\norders [database]: orders\nitems [database]: order_items\norders -> users: user_id\nitems -> orders: order_id',
  'dataFlow': 'source [external]: Source\ningest: Ingest\nqueue [queue]: Queue\nworker: Worker\nstore [database]: Store\nsource -> ingest -> queue -> worker -> store',
  'cloud': 'user [client]: User\ndns [network]: Route 53\nalb [network]: Load balancer\nec2: EC2 instances\nrds [database]: RDS\ns3 [storage]: S3\nuser -> dns -> alb -> ec2\nec2 -> rds\nec2 -> s3',
  'requestLifecycle': 'browser [client]: Browser\ndns [network]: DNS\ntls [network]: TLS handshake\nserver: Web server\napp: Application\ndb [database]: Database\nbrowser -> dns: resolve\nbrowser -> tls: connect\ntls -> server: request\nserver -> app\napp -> db: query',
  'authFlow': 'browser [client]: Browser\napp: Application\nidp [external]: Identity provider\nusers [database]: Users\nbrowser -> app: open page\napp -> idp: sign-in request\nidp -> app: signed token\napp -> users: load user\napp -> browser: session cookie',
  'other': 'a -> b: label',
};

final class DiagramNode {
  const DiagramNode(this.id, this.label, this.kind);

  final String id;
  final String label;
  final String kind;
}

typedef DiagramEdge = ({String from, String to, String? label});

/// Where a node is drawn: its layer (row) and position in the layer.
typedef NodePlace = ({int layer, int column});

/// A diagram written as text. One statement per line:
/// `web -> api: HTTPS`, `a -> b -> c`, `db [database]: Orders DB`, or just a name. Lines starting with `#` are comments.
final class Diagram {
  Diagram._(this.nodes, this.edges);

  final Map<String, DiagramNode> nodes;
  final List<DiagramEdge> edges;

  static const maxNodes = 60;
  static final _definition = RegExp(r'^([^\[\]:>]+?)\s*\[\s*(\w+)\s*\]\s*(?::\s*(.+))?$');
  static final _labelled = RegExp(r'^([^:]+?)\s*:\s*(.+)$');

  static Diagram parse(String source) {
    final nodes = <String, DiagramNode>{};
    final edges = <DiagramEdge>[];
    String? touch(String raw) {
      final id = raw.trim();
      if (id.isEmpty || (!nodes.containsKey(id) && nodes.length >= maxNodes)) return null;
      nodes[id] ??= DiagramNode(id, id, 'service');
      return id;
    }

    for (final raw in source.replaceAll('\r', '').split('\n')) {
      final line = raw.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      if (line.contains('->')) {
        final cut = line.indexOf(':', line.lastIndexOf('->'));
        final label = cut < 0 ? null : line.substring(cut + 1).trim();
        final ids = [for (final p in (cut < 0 ? line : line.substring(0, cut)).split('->')) touch(p)];
        for (var i = 0; i + 1 < ids.length; i++) {
          final (from, to) = (ids[i], ids[i + 1]);
          if (from != null && to != null) edges.add((from: from, to: to, label: i + 2 == ids.length && label != null && label.isNotEmpty ? label : null));
        }
        continue;
      }
      final def = _definition.firstMatch(line);
      final plain = def == null ? _labelled.firstMatch(line) : null;
      final id = touch(def?[1] ?? plain?[1] ?? line);
      if (id == null) continue;
      final kind = def?[2]?.toLowerCase();
      nodes[id] = DiagramNode(id, def?[3]?.trim() ?? plain?[2]?.trim() ?? nodes[id]!.label, nodeKinds.contains(kind) ? kind! : nodes[id]!.kind);
    }
    return Diagram._(nodes, edges);
  }

  /// Layers by the longest path from a start node. Edges that close a cycle are ignored for the layout only.
  Map<String, NodePlace> layout() {
    final out = {for (final id in nodes.keys) id: <String>[]};
    for (final e in edges) {
      if (e.from != e.to) out[e.from]!.add(e.to);
    }
    final state = <String, int>{}; // 1 = on the current path, 2 = finished
    final order = <String>[];
    final forward = <(String, String)>[];
    void visit(String id) {
      state[id] = 1;
      for (final next in out[id]!) {
        if (state[next] == 1) continue;
        forward.add((id, next));
        if (state[next] == null) visit(next);
      }
      state[id] = 2;
      order.add(id);
    }

    for (final id in nodes.keys) {
      if (state[id] == null) visit(id);
    }
    final layer = {for (final id in nodes.keys) id: 0};
    for (final id in order.reversed) {
      for (final (from, to) in forward) {
        if (from == id) layer[to] = math.max(layer[to]!, layer[id]! + 1);
      }
    }
    final used = <int, int>{};
    return {
      for (final id in nodes.keys) id: (layer: layer[id]!, column: used.update(layer[id]!, (n) => n + 1, ifAbsent: () => 0)),
    };
  }

  /// Mermaid flowchart text, readable by GitHub, GitLab and most documentation tools.
  String toMermaid() {
    final ids = {for (final (i, id) in nodes.keys.indexed) id: 'n$i'};
    String clean(String s) => s.replaceAll('"', "'");
    return [
      'flowchart TD',
      for (final n in nodes.values)
        switch (n.kind) {
          'database' || 'storage' => '  ${ids[n.id]}[("${clean(n.label)}")]',
          'client' || 'external' => '  ${ids[n.id]}(["${clean(n.label)}"])',
          'queue' => '  ${ids[n.id]}[["${clean(n.label)}"]]',
          _ => '  ${ids[n.id]}["${clean(n.label)}"]',
        },
      for (final e in edges) '  ${ids[e.from]} -->${e.label == null ? '' : '|"${clean(e.label!)}"|'} ${ids[e.to]}',
    ].join('\n');
  }

  /// The same diagram in words, for screen readers.
  String describe() => nodes.isEmpty
      ? 'Empty diagram'
      : '${nodes.length} components. ${edges.map((e) => '${nodes[e.from]!.label} to ${nodes[e.to]!.label}${e.label == null ? '' : ' (${e.label})'}').join(', ')}';
}
