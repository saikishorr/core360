import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/revision.dart';
import '../../core/entities/entity_types.dart';
import '../../core/forms/form_engine.dart';
import '../../core/utils/formatters.dart';
import '../forms/entity_forms.dart';
import '../onboarding/starter_import.dart';

/// Imports decks (with cards) and exams (with a subject → topic syllabus) from a JSON file in the same friendly style
/// as the starter template: dates as YYYY-MM-DD, enum values in any casing, `"example": true` entries and `_` keys
/// ignored. Ids are derived from names, so importing the same file twice adds nothing new.
///
/// ```json
/// { "format": "core360-revision",
///   "exams": [{ "name": "IBPS PO", "examDate": "2026-10-04", "maxScore": 100,
///               "syllabus": [{ "subject": "Quant", "topics": [{ "title": "Percentages", "marks": 5 }] }] }],
///   "decks": [{ "name": "Quant PYQs", "mode": "exam", "exam": "IBPS PO",
///               "cards": [{ "question": "20% of 150?", "answer": "30", "topic": "Percentages", "source": "previousYear", "year": 2024 }] }] }
/// ```
final class RevisionImport {
  RevisionImport(this.store);

  static const format = 'core360-revision';
  static const _namespace = '8a4f3c61-2d7e-4b1a-9e55-0c7d2f6b9a13';
  static const _uuid = Uuid();

  final LocalStore store;
  final report = StarterImportReport();

  /// Exam name (lower case) → id, and "exam|topic title" (lower case) → syllabus topic id.
  final _exams = <String, String>{};
  final _topics = <String, String>{};

  static Future<StarterImportReport> run(LocalStore store, String json) => RevisionImport(store)._run(json);

  Future<StarterImportReport> _run(String json) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(json);
    } on FormatException catch (e) {
      throw FormatException('The file is not valid JSON (${e.message}). Check for a missing comma or quote.');
    }
    if (decoded is! Map || decoded['format'] != format) {
      throw const FormatException('This is not a Core360 revision file ("format" must be "core360-revision").');
    }
    for (final e in _list(decoded['exams'])) {
      await _exam(e);
    }
    for (final d in _list(decoded['decks'])) {
      await _deck(d);
    }
    return report;
  }

  Iterable<Map<String, dynamic>> _list(Object? v) sync* {
    if (v is! List) return;
    for (final item in v) {
      if (item is! Map) continue;
      final m = item.cast<String, dynamic>();
      if (m['example'] == true) {
        report.examplesSkipped++;
        continue;
      }
      yield m;
    }
  }

  Future<void> _exam(Map<String, dynamic> e) async {
    final name = _text(e['name']);
    if (name == null) {
      report.problems.add('Exam without a name');
      return;
    }
    final id = await _put(EntityType.exam, 'exam|$name', {
      'name': name,
      'examDate': _date(e['examDate'] ?? e['date']),
      'maxScore': _num(e['maxScore']),
      'targetScore': _num(e['targetScore']),
      'notes': _text(e['notes']),
    }, 'Exam "$name"');
    if (id == null) return;
    _exams[name.toLowerCase()] = id;
    var order = 0;
    for (final subject in _list(e['syllabus'])) {
      final title = _text(subject['subject'] ?? subject['title']);
      if (title == null) continue;
      final subjectId = await _topic(id, name, title, null, subject, order++);
      if (subjectId == null) continue;
      var inner = 0;
      for (final t in _list(subject['topics'])) {
        final topicTitle = _text(t['title'] ?? t['topic']);
        if (topicTitle != null) await _topic(id, name, topicTitle, subjectId, t, inner++, subject: title);
      }
    }
  }

  Future<String?> _topic(String examId, String exam, String title, String? parentId, Map<String, dynamic> t, int order, {String? subject}) async {
    final id = await _put(EntityType.syllabusTopic, 'topic|$exam|${subject ?? ''}|$title', {
      'examId': examId,
      'parentTopicId': parentId,
      'title': title,
      'marksWeight': _int(t['marks'] ?? t['marksWeight'], 0, 10000) ?? 0,
      'status': _enum(t['status'], const ['notStarted', 'inProgress', 'covered', 'revised']),
      'sortOrder': order,
    }, 'Topic "$title"');
    if (id != null) _topics['${exam.toLowerCase()}|${title.toLowerCase()}'] = id;
    return id;
  }

  Future<void> _deck(Map<String, dynamic> d) async {
    final name = _text(d['name']);
    if (name == null) {
      report.problems.add('Deck without a name');
      return;
    }
    final exam = _text(d['exam']);
    final examId = exam == null ? null : _exams[exam.toLowerCase()] ?? await _existingExam(exam);
    if (exam != null && examId == null) report.problems.add('Deck "$name": exam "$exam" not found – imported without the link');
    final deckId = await _put(EntityType.reviewDeck, 'deck|$name', {
      'name': name,
      'kind': _enum(d['mode'] ?? d['kind'], const ['general', 'exam', 'interview']) ?? (examId != null ? 'exam' : 'general'),
      'examId': examId,
      'description': _text(d['description']),
    }, 'Deck "$name"');
    if (deckId == null) return;
    for (final c in _list(d['cards'])) {
      final q = _text(c['question'] ?? c['front']);
      if (q == null) {
        report.problems.add('Card without a question in "$name"');
        continue;
      }
      final topic = _text(c['topic']);
      final topicId = exam == null || topic == null ? null : _topics['${exam.toLowerCase()}|${topic.toLowerCase()}'];
      final source = _enum(c['source'], const ['manual', 'previousYear', 'import']) ?? 'import';
      await _put(
        EntityType.reviewCard,
        'card|$name|$q',
        Revision.newCard(deckId, question: q, answer: _text(c['answer'] ?? c['back']), topic: topic, tags: _text(c['tags']), syllabusTopicId: topicId, source: source, year: _int(c['year'], 1900, 2100)),
        'Card "${q.length > 40 ? '${q.substring(0, 40)}…' : q}"',
      );
    }
  }

  Future<String?> _existingExam(String name) async =>
      (await store.all(EntityType.exam)).where((e) => (e['name'] as String?)?.toLowerCase() == name.toLowerCase()).firstOrNull?['id'] as String?;

  /// Same defaults, required-field checks and validation as the editor; deterministic id from [key].
  Future<String?> _put(EntityType type, String key, Json fields, String label) async {
    final name = '${type.typeName}|${key.trim().toLowerCase()}';
    final id = await store.recordId(type, 'revision:$name', earlierId: _uuid.v5(_namespace, name));
    if (await store.get(type, id) != null) {
      report.alreadyThere++;
      return id;
    }
    final def = entityForms[type];
    var data = <String, dynamic>{...?def?.defaults?.call()};
    fields.forEach((k, v) {
      if (v != null) data[k] = v;
    });
    data['id'] = id;
    if (def?.beforeSave != null) data = def!.beforeSave!(data);
    final errors = <String>[
      for (final f in def?.fields ?? const <FieldSpec>[])
        if (f.required && f.visibleWhen?.call(data) != false && (data[f.key] == null || (data[f.key] is String && (data[f.key] as String).trim().isEmpty))) '"${f.label}" is missing',
      ...?def?.validate?.call(data).values,
    ];
    if (errors.isNotEmpty) {
      report.problems.add('$label: ${errors.join(', ')}');
      return null;
    }
    await store.save(type, data);
    report.added[type.label] = (report.added[type.label] ?? 0) + 1;
    return id;
  }

  static String? _text(Object? v) {
    if (v is! String) return v is num ? '$v' : null;
    final t = v.trim();
    return t.isEmpty ? null : t;
  }

  static num? _num(Object? v) => v is num ? v : (v is String ? num.tryParse(v.trim()) : null);

  static int? _int(Object? v, int min, int max) {
    final n = v is num ? v.round() : (v is String ? int.tryParse(v.trim()) : null);
    return n?.clamp(min, max);
  }

  static String? _date(Object? v) {
    if (v is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(v.trim())) return null;
    final d = DateTime.tryParse(v.trim());
    return d == null ? null : AppTime.isoDate(d);
  }

  static String? _enum(Object? v, List<String> allowed) {
    if (v is! String) return null;
    String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[\s_\-]'), '');
    return allowed.where((a) => norm(a) == norm(v)).firstOrNull;
  }
}
