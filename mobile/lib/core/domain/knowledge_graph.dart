import 'dart:math' as math;

import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'knowledge.dart';
import 'snapshot.dart';

/// A short name for any record: its title or name, otherwise the first line of its text.
String recordTitle(EntityType type, Json r) {
  if (type == EntityType.studySession) {
    final at = r.utc('startUtc');
    return at == null ? type.label : 'Studied ${DateFmt.duration(r.integer('durationMinutes'))} on ${DateFmt.shortDate(AppTime.local(at))}';
  }
  for (final key in const ['title', 'name', 'topic', 'jobTitle', 'roundName', 'summary', 'versionName', 'number', 'merchant', 'question', 'content', 'notes']) {
    final value = r[key];
    if (value is! String) continue;
    final line = value.split('\n').map((l) => l.trim()).firstWhere((l) => l.isNotEmpty, orElse: () => '');
    if (line.isNotEmpty) return line.length > 80 ? '${line.substring(0, 79)}…' : line;
  }
  return type.label;
}

/// Records that can be connected by hand and that the graph shows.
const linkableTypes = {
  EntityType.note,
  EntityType.learningEntry,
  EntityType.learningTopic,
  EntityType.libraryItem,
  EntityType.learningRoadmap,
  EntityType.studySession,
  EntityType.skill,
  EntityType.goal,
  EntityType.taskItem,
  EntityType.project,
  EntityType.decisionEntry,
  EntityType.lifeEvent,
  EntityType.workJournalEntry,
  EntityType.certification,
  EntityType.exam,
  EntityType.company,
  EntityType.jobApplication,
  EntityType.codeSnippet,
  EntityType.architectureDiagram,
  EntityType.infraAsset,
  EntityType.serviceIncident,
  EntityType.deployment,
  EntityType.devIssue,
  EntityType.databaseInstance,
  EntityType.client,
  EntityType.document,
  EntityType.researchNote,
};

/// Fields of knowledge records that name another record.
const _references = {
  'projectId': EntityType.project,
  'goalId': EntityType.goal,
  'skillId': EntityType.skill,
  'learningTopicId': EntityType.learningTopic,
  'roadmapId': EntityType.learningRoadmap,
  'infraAssetId': EntityType.infraAsset,
};

/// Types whose references are drawn. Tasks and bugs are left out: a project with hundreds of them would hide everything
/// else. They still appear when they are linked by hand.
const _referencing = [
  EntityType.note,
  EntityType.learningEntry,
  EntityType.learningTopic,
  EntityType.libraryItem,
  EntityType.studySession,
  EntityType.decisionEntry,
  EntityType.lifeEvent,
  EntityType.codeSnippet,
  EntityType.architectureDiagram,
];

typedef GraphNode = ({String id, EntityType type, Json record, String title});
typedef GraphEdge = ({String a, String b});

/// How notes, learning and work are connected: `[[links]]` in notes, links made by hand and references such as the project
/// of a note.
final class KnowledgeGraph {
  KnowledgeGraph._(this.nodes, this.edges, this.unlinkedNotes, this.hidden) {
    for (final e in edges) {
      (_neighbours[e.a] ??= {}).add(e.b);
      (_neighbours[e.b] ??= {}).add(e.a);
    }
  }

  /// Every node has at least one connection.
  final Map<String, GraphNode> nodes;
  final List<GraphEdge> edges;

  /// Notes nothing is connected to.
  final int unlinkedNotes;

  /// Connected records left out because of the size limit.
  final int hidden;
  final Map<String, Set<String>> _neighbours = {};

  Set<String> neighbours(String id) => _neighbours[id] ?? const {};

  /// With [focus], only records within [depth] steps of it. At most [limit] records, the best connected first.
  static KnowledgeGraph build(DataSnapshot s, {String? focus, int depth = 2, int limit = 120}) {
    final index = <String, (EntityType, Json)>{for (final t in linkableTypes) for (final r in s[t]) r.id: (t, r)};
    final pairs = <(String, String)>{};
    void connect(String? a, String? b) {
      if (a == null || b == null || a == b || !index.containsKey(a) || !index.containsKey(b)) return;
      pairs.add(a.compareTo(b) < 0 ? (a, b) : (b, a));
    }

    // Newest note wins when two have the same title, like Knowledge.resolve.
    final byTitle = <String, Json>{};
    for (final n in s[EntityType.note]) {
      final title = n.str('title').trim().toLowerCase();
      if (title.isEmpty) continue;
      final other = byTitle[title];
      if (other == null || n.str('updatedAtUtc').compareTo(other.str('updatedAtUtc')) > 0) byTitle[title] = n;
    }
    for (final (type, field) in const [(EntityType.note, 'content'), (EntityType.learningEntry, 'details'), (EntityType.learningTopic, 'notes')]) {
      for (final r in s[type]) {
        for (final link in Knowledge.links(r.str(field))) {
          connect(r.id, byTitle[link.toLowerCase()]?.id);
        }
      }
    }
    for (final l in s[EntityType.recordLink]) {
      connect(l.strOrNull('fromId'), l.strOrNull('toId'));
    }
    for (final type in _referencing) {
      for (final r in s[type]) {
        for (final field in _references.keys) {
          connect(r.id, r.strOrNull(field));
        }
      }
    }

    final degree = <String, int>{};
    final around = <String, Set<String>>{};
    for (final (a, b) in pairs) {
      degree.update(a, (n) => n + 1, ifAbsent: () => 1);
      degree.update(b, (n) => n + 1, ifAbsent: () => 1);
      (around[a] ??= {}).add(b);
      (around[b] ??= {}).add(a);
    }

    var keep = degree.keys.toList();
    if (focus != null) {
      final reached = {focus};
      var edge = {focus};
      for (var i = 0; i < depth; i++) {
        edge = {for (final id in edge) ...?around[id]}..removeAll(reached);
        reached.addAll(edge);
      }
      keep = reached.where(index.containsKey).toList();
    }
    keep.sort((a, b) {
      if (a == focus || b == focus) return a == focus ? -1 : 1;
      final c = (degree[b] ?? 0).compareTo(degree[a] ?? 0);
      return c != 0 ? c : a.compareTo(b);
    });
    final hidden = math.max<int>(0, keep.length - limit);
    final kept = keep.take(limit).toSet();
    return KnowledgeGraph._(
      {for (final id in keep.take(limit)) id: (id: id, type: index[id]!.$1, record: index[id]!.$2, title: recordTitle(index[id]!.$1, index[id]!.$2))},
      [for (final (a, b) in pairs) if (kept.contains(a) && kept.contains(b)) (a: a, b: b)],
      s[EntityType.note].where((n) => !degree.containsKey(n.id)).length,
      hidden,
    );
  }

  /// Positions between 0 and 1. The same graph is always drawn the same way: connected records pull together, all others
  /// push apart.
  Map<String, ({double x, double y})> layout({int rounds = 160}) {
    final ids = nodes.keys.toList();
    final n = ids.length;
    if (n == 0) return const {};
    if (n == 1) return {ids.first: (x: 0.5, y: 0.5)};
    final at = {for (final (i, id) in ids.indexed) id: i};
    final xs = List.filled(n, 0.0), ys = List.filled(n, 0.0);
    for (var i = 0; i < n; i++) {
      // Start on a sunflower spiral: well spread and free of chance.
      final radius = math.sqrt((i + 0.5) / n), angle = i * 2.399963229728653;
      xs[i] = radius * math.cos(angle);
      ys[i] = radius * math.sin(angle);
    }
    final springs = [for (final e in edges) (at[e.a]!, at[e.b]!)];
    final ideal = 1.6 / math.sqrt(n);
    var heat = 0.12;
    for (var round = 0; round < rounds; round++) {
      final dx = List.filled(n, 0.0), dy = List.filled(n, 0.0);
      for (var i = 0; i < n; i++) {
        for (var j = i + 1; j < n; j++) {
          final x = xs[i] - xs[j], y = ys[i] - ys[j];
          final d2 = math.max(x * x + y * y, 1e-6);
          final push = ideal * ideal / d2;
          dx[i] += x * push;
          dy[i] += y * push;
          dx[j] -= x * push;
          dy[j] -= y * push;
        }
        // Keeps separate groups from drifting away.
        dx[i] -= xs[i] * 0.05;
        dy[i] -= ys[i] * 0.05;
      }
      for (final (i, j) in springs) {
        final x = xs[i] - xs[j], y = ys[i] - ys[j];
        final pull = math.sqrt(x * x + y * y) / ideal;
        dx[i] -= x * pull;
        dy[i] -= y * pull;
        dx[j] += x * pull;
        dy[j] += y * pull;
      }
      for (var i = 0; i < n; i++) {
        final d = math.max(math.sqrt(dx[i] * dx[i] + dy[i] * dy[i]), 1e-6);
        xs[i] += dx[i] / d * math.min(d, heat);
        ys[i] += dy[i] / d * math.min(d, heat);
      }
      heat *= 0.975;
    }
    final (minX, maxX) = (xs.reduce(math.min), xs.reduce(math.max));
    final (minY, maxY) = (ys.reduce(math.min), ys.reduce(math.max));
    double scale(double v, double min, double max) => max - min < 1e-9 ? 0.5 : (v - min) / (max - min);
    return {for (final (i, id) in ids.indexed) id: (x: scale(xs[i], minX, maxX), y: scale(ys[i], minY, maxY))};
  }
}
