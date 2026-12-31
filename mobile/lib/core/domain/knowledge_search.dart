import 'dart:math' as math;

import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/json.dart';
import 'knowledge_graph.dart';
import 'secrets.dart';
import 'snapshot.dart';

typedef KnowledgeHit = ({EntityType type, Json record, String title, String excerpt});

/// Full-text search over everything the user wrote down, not only notes.
abstract final class KnowledgeSearch {
  /// Searched fields of each type; the first one is the title.
  static const fields = <EntityType, List<String>>{
    EntityType.note: ['title', 'content', 'category', 'tags'],
    EntityType.learningEntry: ['topic', 'details', 'whyItMatters', 'practicalUse', 'examples', 'relatedConcepts'],
    EntityType.learningTopic: ['title', 'concept', 'howItWorks', 'architecture', 'examples', 'ownExplanation', 'exercises', 'notes'],
    EntityType.libraryItem: ['title', 'author', 'notes', 'tags'],
    EntityType.codeSnippet: ['title', 'description', 'category', 'tags', 'language'],
    EntityType.decisionEntry: ['title', 'context', 'options', 'choice', 'reasoning', 'expectedOutcome', 'actualOutcome', 'tags'],
    EntityType.architectureDiagram: ['title', 'diagramText', 'notes'],
    EntityType.serviceIncident: ['title', 'impact', 'timeline', 'rootCause', 'resolution', 'prevention'],
    EntityType.workJournalEntry: ['title', 'details', 'impact', 'tags'],
  };

  static List<String> tagsOf(Json r) => [for (final t in r.str('tags').split(',')) if (t.trim().isNotEmpty) t.trim()];

  /// Tags and note categories with the number of records that carry them, most used first.
  static List<(String, int)> tags(DataSnapshot s) {
    final names = <String, String>{};
    final count = <String, int>{};
    for (final type in fields.keys) {
      for (final r in s[type]) {
        for (final t in {...tagsOf(r), if (type == EntityType.note && r.str('category').trim().isNotEmpty) r.str('category').trim()}) {
          names.putIfAbsent(t.toLowerCase(), () => t);
          count.update(t.toLowerCase(), (n) => n + 1, ifAbsent: () => 1);
        }
      }
    }
    return [for (final e in count.entries) (names[e.key]!, e.value)]..sort((a, b) => b.$2 != a.$2 ? b.$2.compareTo(a.$2) : a.$1.toLowerCase().compareTo(b.$1.toLowerCase()));
  }

  /// Records that contain every word of [query] and carry [tag]. Matches in the title come first, then the newest.
  static List<KnowledgeHit> find(DataSnapshot s, String query, {String? tag, EntityType? type, int limit = 80}) {
    final words = query.trim().toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final wanted = tag?.toLowerCase();
    final hits = <(int, String, KnowledgeHit)>[];
    for (final MapEntry(key: t, value: names) in fields.entries) {
      if (type != null && t != type) continue;
      for (final r in s[t]) {
        if (wanted != null && !tagsOf(r).any((x) => x.toLowerCase() == wanted) && r.str('category').trim().toLowerCase() != wanted) continue;
        final texts = [for (final f in names) r.str(f)];
        final lower = [for (final x in texts) x.toLowerCase()];
        if (!words.every((w) => lower.any((x) => x.contains(w)))) continue;
        final inTitle = words.isNotEmpty && words.every(lower.first.contains);
        hits.add((inTitle ? 0 : 1, r.str('updatedAtUtc'), (type: t, record: r, title: recordTitle(t, r), excerpt: _excerpt(texts.skip(1), words))));
      }
    }
    hits.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : b.$2.compareTo(a.$2));
    return [for (final h in hits.take(limit)) h.$3];
  }

  /// The passage around the first match, on one line and without secrets.
  static String _excerpt(Iterable<String> texts, List<String> words) {
    for (final word in [...words, '']) {
      for (final text in texts) {
        final at = text.toLowerCase().indexOf(word);
        if (at < 0 || text.trim().isEmpty) continue;
        final from = math.max(0, at - 40), to = math.min(text.length, at + 100);
        final plain = SecretScanner.mask(text.substring(from, to)).replaceAll(RegExp(r'[`*_#>|]+|\[\[|\]\]'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
        if (plain.isNotEmpty) return '${from > 0 ? '…' : ''}$plain${to < text.length ? '…' : ''}';
      }
    }
    return '';
  }
}
