import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../../core/db/local_store.dart';
import '../../core/entities/entity_types.dart';
import '../../core/forms/form_engine.dart';
import '../../core/utils/formatters.dart';
import '../forms/entity_forms.dart';

/// Result of importing a starter file.
final class StarterImportReport {
  final Map<String, int> added = {};
  int alreadyThere = 0;
  int examplesSkipped = 0;
  final List<String> problems = [];

  int get addedTotal => added.values.fold(0, (a, b) => a + b);

  String summary() {
    final parts = [
      if (addedTotal > 0) 'Added $addedTotal item(s)',
      if (addedTotal == 0) 'Nothing new to add',
      if (alreadyThere > 0) '$alreadyThere already existed',
      if (examplesSkipped > 0) '$examplesSkipped example(s) skipped',
      if (problems.isNotEmpty) '${problems.length} problem(s)',
    ];
    return parts.join(' · ');
  }
}

/// Imports a hand-written (or ChatGPT-filled) "starter" JSON file with friendly fields:
/// rupee amounts as plain numbers, dates as YYYY-MM-DD, enum values in any casing.
///
/// Every record goes through the same defaults, required-field checks and validation as the editor,
/// and gets a deterministic id derived from its name, so importing the same file twice adds nothing new.
/// Entries marked `"example": true` are ignored. Keys starting with `_` are comments.
final class StarterImport {
  StarterImport(this.store, {DateTime? today}) : today = today ?? AppTime.today();

  static const format = 'core360-starter';
  static const _namespace = '2f0b8f0e-5c55-4f9b-9a3c-6d1b2c0e7a41';
  static const _uuid = Uuid();

  final LocalStore store;
  final DateTime today;
  final report = StarterImportReport();
  final Map<String, String> _categoryIds = {};

  static Future<StarterImportReport> run(LocalStore store, String json, {DateTime? today}) => StarterImport(store, today: today)._run(json);

  Future<StarterImportReport> _run(String json) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(json);
    } on FormatException catch (e) {
      throw FormatException('The file is not valid JSON (${e.message}). Check for a missing comma or quote.');
    }
    if (decoded is! Map || decoded['format'] != format) {
      throw const FormatException('This is not a Core360 starter file ("format" must be "core360-starter").');
    }
    final root = decoded.cast<String, dynamic>();

    final about = _text(root['aboutMe']);
    if (about != null) {
      await _put(EntityType.note, 'about-me', {'kind': 'note', 'title': 'About me', 'content': about, 'category': 'Profile', 'isPinned': true}, 'About me');
    }
    for (final (i, e) in _items(root, 'notes')) {
      final title = _text(e['title']);
      await _put(EntityType.note, title ?? 'note-$i', {'title': title, 'content': _text(e['content']) ?? '', 'category': _text(e['category']), 'entryDate': _date(e['date'])}, 'notes[$i]');
    }

    for (final (i, e) in _items(root, 'habits')) {
      final name = _text(e['name']);
      await _put(EntityType.habit, name ?? 'habit-$i', {
        'name': name,
        'description': _text(e['why']),
        'frequency': _enum(e['frequency'], const ['daily', 'weekly', 'monthly']),
        'targetCount': _int(e['timesPerPeriod'], min: 1, max: 100),
        'reminderTime': _time(e['reminderTime']),
        'startDate': _date(e['startDate']),
        if (e['isRecovery'] == true) 'icon': 'recovery',
      }, 'habits[$i] ${name ?? ''}');
    }

    for (final (i, e) in _items(root, 'goals')) {
      final title = _text(e['title']);
      final key = title ?? 'goal-$i';
      final goalId = await _put(EntityType.goal, key, {
        'title': title,
        'description': _text(e['description']),
        'area': _enum(e['area'], const ['life', 'finance', 'career', 'health', 'learning']),
        'horizon': _enum(e['horizon'], const ['shortTerm', 'longTerm']),
        'status': _enum(e['status'], const ['notStarted', 'inProgress', 'onHold', 'completed', 'abandoned']) ?? 'inProgress',
        'targetDate': _date(e['targetDate']),
        'targetAmountMinor': _money(e['targetAmount']),
      }, 'goals[$i] ${title ?? ''}');
      if (goalId == null) continue;
      for (final (j, m) in _list(e['milestones'])) {
        final t = _text(m['title']);
        await _put(EntityType.goalMilestone, '$key/${t ?? j}', {'goalId': goalId, 'title': t, 'dueDate': _date(m['dueDate']), 'isCompleted': m['done'] == true, 'sortOrder': j}, 'goals[$i].milestones[$j]');
      }
    }

    for (final (i, e) in _items(root, 'accounts')) {
      final name = _text(e['name']);
      await _put(EntityType.financialAccount, name ?? 'account-$i', {
        'name': name,
        'accountType': _enum(e['type'], const ['cash', 'bank', 'creditCard', 'digitalWallet', 'investment', 'loan', 'custom']),
        'openingBalanceMinor': _money(e['currentBalance'], allowNegative: true),
        'institution': _text(e['bank']),
      }, 'accounts[$i] ${name ?? ''}');
    }

    for (final (i, e) in _items(root, 'savingsGoals')) {
      final name = _text(e['name']);
      final key = name ?? 'savings-$i';
      final id = await _put(EntityType.savingsGoal, key, {
        'name': name,
        'description': _text(e['notes']),
        'targetAmountMinor': _money(e['targetAmount']),
        'targetDate': _date(e['targetDate']),
      }, 'savingsGoals[$i] ${name ?? ''}');
      final saved = _money(e['alreadySaved']);
      if (id != null && saved != null && saved > 0) {
        await _put(EntityType.savingsContribution, '$key/already-saved', {'savingsGoalId': id, 'amountMinor': saved, 'date': AppTime.isoDate(today), 'notes': 'Saved before using Core360'}, 'savingsGoals[$i].alreadySaved');
      }
    }

    for (final (i, e) in _items(root, 'budgets')) {
      final name = _text(e['name']);
      final category = _text(e['category']);
      await _put(EntityType.budget, name ?? 'budget-$i', {
        'name': name,
        'categoryId': category == null ? null : await _expenseCategory(category),
        'limitMinor': _money(e['monthlyLimit']),
        'alertThresholdPercent': _int(e['alertAtPercent'], min: 50, max: 100),
      }, 'budgets[$i] ${name ?? ''}');
    }

    for (final (i, e) in _items(root, 'subscriptions')) {
      final name = _text(e['name']);
      await _put(EntityType.subscription, name ?? 'subscription-$i', {
        'name': name,
        'amountMinor': _money(e['amount']),
        'billingCycle': _enum(e['billingCycle'], const ['weekly', 'monthly', 'quarterly', 'halfYearly', 'yearly']),
        'nextRenewalDate': _date(e['nextRenewalDate']),
        'notes': _text(e['notes']),
      }, 'subscriptions[$i] ${name ?? ''}');
    }

    for (final (i, e) in _items(root, 'loans')) {
      final name = _text(e['name']);
      final rate = e['interestRatePercent'];
      await _put(EntityType.loan, name ?? 'loan-$i', {
        'name': name,
        'direction': _enum(e['direction'], const ['borrowed', 'lent']),
        'loanKind': _enum(e['kind'], const ['homeLoan', 'vehicleLoan', 'personalLoan', 'educationLoan', 'creditCardEmi', 'informal', 'other']),
        'counterparty': _text(e['lenderOrBorrower']),
        'principalMinor': _money(e['principal']),
        if (rate is num && rate >= 0) '_rate': rate,
        'tenureMonths': _int(e['tenureMonths'], min: 1, max: 600),
        'emiAmountMinor': _money(e['emiAmount']),
        'emiDayOfMonth': _int(e['emiDayOfMonth'], min: 1, max: 31),
        'startDate': _date(e['startDate']),
      }, 'loans[$i] ${name ?? ''}');
    }

    for (final (i, e) in _items(root, 'employment')) {
      final company = _text(e['company']);
      final role = _text(e['role']);
      final end = _date(e['endDate']);
      final key = '${company ?? i}/${role ?? ''}';
      final id = await _put(EntityType.employment, key, {
        'companyName': company,
        'role': role,
        'employmentType': _enum(e['type'], const ['fullTime', 'partTime', 'contract', 'internship', 'freelance']),
        'startDate': _date(e['startDate']),
        'endDate': end,
        'isCurrent': end == null,
        'location': _text(e['location']),
        'notes': _text(e['notes']),
      }, 'employment[$i] ${company ?? ''}');
      final ctc = _money(e['annualCtc']);
      final net = _money(e['monthlyInHand']);
      if (id != null && (ctc != null || net != null)) {
        await _put(EntityType.salaryRecord, '$key/joining', {
          'employmentId': id,
          'kind': 'joining',
          'effectiveDate': _date(e['startDate']),
          'title': role,
          'annualCtcMinor': ctc,
          'monthlyNetMinor': net,
        }, 'employment[$i] salary');
      }
    }

    for (final (i, e) in _items(root, 'skills')) {
      final name = _text(e['name']);
      await _put(EntityType.skill, name ?? 'skill-$i', {
        'name': name,
        'category': _enum(e['category'], const ['programmingLanguage', 'framework', 'database', 'cloud', 'devOps', 'systemDesign', 'dataStructuresAlgorithms', 'communication', 'professional', 'other']),
        'proficiency': _int(e['currentLevel'], min: 0, max: 5),
        'targetProficiency': _int(e['targetLevel'], min: 0, max: 5),
        'resources': _text(e['resources']),
        'notes': _text(e['notes']),
      }, 'skills[$i] ${name ?? ''}');
    }

    for (final (i, e) in _items(root, 'learningRoadmaps')) {
      final title = _text(e['title']);
      final key = title ?? 'roadmap-$i';
      final id = await _put(EntityType.learningRoadmap, key, {
        'title': title,
        'description': _text(e['description']),
        'kind': _enum(e['kind'], const ['technology', 'examination', 'certification', 'other']),
        'targetDate': _date(e['targetDate']),
      }, 'learningRoadmaps[$i] ${title ?? ''}');
      if (id == null) continue;
      for (final (j, t) in _list(e['topics'])) {
        final topic = _text(t['title']);
        final hours = t['estimatedHours'];
        await _put(EntityType.roadmapTopic, '$key/${topic ?? j}', {
          'roadmapId': id,
          'title': topic,
          if (hours is num && hours >= 0) 'estimatedHours': hours,
          'dueDate': _date(t['dueDate']),
          'sortOrder': j,
        }, 'learningRoadmaps[$i].topics[$j]');
      }
    }

    for (final (i, e) in _items(root, 'projects')) {
      final name = _text(e['name']);
      final key = name ?? 'project-$i';
      final id = await _put(EntityType.project, key, {
        'name': name,
        'description': _text(e['description']),
        'techStack': _text(e['techStack']),
        'status': _enum(e['status'], const ['idea', 'planning', 'active', 'onHold', 'completed', 'archived']),
        'startDate': _date(e['startDate']),
        'targetDate': _date(e['targetDate']),
        'repositoryUrl': _text(e['repositoryUrl']),
        'requirements': _text(e['features']),
      }, 'projects[$i] ${name ?? ''}');
      if (id == null) continue;
      for (final (j, m) in _list(e['milestones'])) {
        final t = _text(m['title']);
        await _put(EntityType.projectMilestone, '$key/${t ?? j}', {'projectId': id, 'title': t, 'dueDate': _date(m['dueDate']), 'isCompleted': m['done'] == true}, 'projects[$i].milestones[$j]');
      }
    }

    for (final (i, e) in _items(root, 'jobApplications')) {
      final company = _text(e['company']);
      final title = _text(e['jobTitle']);
      final companyId = company == null ? null : await _put(EntityType.company, company, {'name': company, 'location': _text(e['location'])}, 'jobApplications[$i] company');
      await _put(EntityType.jobApplication, '${company ?? i}/${title ?? ''}', {
        'companyId': companyId,
        'jobTitle': title,
        'stage': _enum(e['stage'], applicationStages),
        'location': _text(e['location']),
        'workMode': _enum(e['workMode'], const ['onsite', 'remote', 'hybrid']),
        'expectedSalaryMinor': _money(e['expectedAnnualSalary']),
        'appliedOn': _date(e['appliedOn']),
        'source': _text(e['source']),
        'notes': _text(e['notes']),
      }, 'jobApplications[$i] ${title ?? ''}');
    }

    for (final (i, e) in _items(root, 'certifications')) {
      final name = _text(e['name']);
      await _put(EntityType.certification, name ?? 'certification-$i', {
        'name': name,
        'issuingOrganization': _text(e['issuedBy']),
        'issuedOn': _date(e['issuedOn']),
        'expiresOn': _date(e['expiresOn']),
      }, 'certifications[$i] ${name ?? ''}');
    }

    for (final (i, e) in _items(root, 'tasks')) {
      final title = _text(e['title']);
      final rule = switch (_enum(e['repeat'], const ['daily', 'weekly', 'weekdays', 'monthly', 'yearly'])) {
        'daily' => 'FREQ=DAILY',
        'weekly' => 'FREQ=WEEKLY',
        'weekdays' => 'FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR',
        'monthly' => 'FREQ=MONTHLY',
        'yearly' => 'FREQ=YEARLY',
        _ => null,
      };
      var due = AppTime.parseDate(_date(e['dueDate']));
      if (due == null && rule != null) due = today;
      await _put(EntityType.taskItem, title ?? 'task-$i', {
        'title': title,
        'description': _text(e['description']),
        'priority': _enum(e['priority'], priorities),
        'category': _text(e['category']),
        'dueAtUtc': due == null ? null : AppTime.isoUtc(AppTime.toUtc(DateTime(due.year, due.month, due.day, 18))),
        'recurrenceRule': rule,
      }, 'tasks[$i] ${title ?? ''}');
    }

    for (final (i, e) in _items(root, 'healthBaseline')) {
      final metric = _enum(e['metric'], const ['sleep', 'water', 'weight', 'workout', 'meal', 'steps', 'mood']);
      final value = e['value'];
      final date = _date(e['date']) ?? AppTime.isoDate(today);
      await _put(EntityType.healthRecord, '$metric/$date', {'metric': metric, 'value': value is num ? value : null, 'date': date, 'notes': _text(e['notes'])}, 'healthBaseline[$i]');
    }

    return report;
  }

  // ------------------------------------------------------------------ saving

  /// Saves one record through the editor's rules. Returns its id (also when it already existed), or null when invalid.
  Future<String?> _put(EntityType type, String key, Json fields, String label) async {
    final id = _uuid.v5(_namespace, '${type.typeName}|${key.trim().toLowerCase()}');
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

    final errors = <String>[];
    for (final f in def?.fields ?? const <FieldSpec>[]) {
      if (!f.required || f.visibleWhen?.call(data) == false) continue;
      final v = data[f.key];
      if (v == null || (v is String && v.trim().isEmpty)) errors.add('"${f.label}" is missing');
    }
    errors.addAll(def?.validate?.call(data).values ?? const <String>[]);
    if (errors.isNotEmpty) {
      report.problems.add('${label.trim()}: ${errors.join(', ')}');
      return null;
    }
    await store.save(type, data);
    report.added[type.label] = (report.added[type.label] ?? 0) + 1;
    return id;
  }

  Future<String> _expenseCategory(String name) async {
    final cached = _categoryIds[name.toLowerCase()];
    if (cached != null) return cached;
    final existing = (await store.all(EntityType.financialCategory)).where((c) => c['kind'] == 'expense' && (c['name'] as String? ?? '').toLowerCase() == name.toLowerCase()).firstOrNull;
    final id = existing?['id'] as String? ?? await _put(EntityType.financialCategory, 'expense/$name', {'name': name, 'kind': 'expense'}, 'category $name');
    return _categoryIds[name.toLowerCase()] = id!;
  }

  // ------------------------------------------------------------------ parsing

  Iterable<(int, Map<String, dynamic>)> _items(Map<String, dynamic> root, String section) sync* {
    final value = root[section];
    if (value == null) return;
    if (value is! List) {
      report.problems.add('"$section" must be a list [ ... ]');
      return;
    }
    for (final (i, e) in _list(value)) {
      if (e['example'] == true) {
        report.examplesSkipped++;
        continue;
      }
      yield (i, e);
    }
  }

  Iterable<(int, Map<String, dynamic>)> _list(Object? value) sync* {
    if (value is! List) return;
    for (var i = 0; i < value.length; i++) {
      final e = value[i];
      if (e is Map) yield (i, e.cast<String, dynamic>());
    }
  }

  static String? _text(Object? v) {
    if (v is List) v = v.whereType<String>().join('\n');
    if (v is! String) return v is num ? '$v' : null;
    final t = v.trim();
    return t.isEmpty ? null : t;
  }

  /// Rupees (number or text such as "1,50,000" / "₹2,500.50") to paise.
  static int? _money(Object? v, {bool allowNegative = false}) {
    num? n;
    if (v is num) n = v;
    if (v is String) n = num.tryParse(v.replaceAll(RegExp(r'[₹,\s]|Rs\.?|INR', caseSensitive: false), ''));
    if (n == null || (!allowNegative && n < 0)) return null;
    return (n * 100).round();
  }

  static int? _int(Object? v, {required int min, required int max}) {
    final n = v is num ? v.round() : (v is String ? int.tryParse(v.trim()) : null);
    return n?.clamp(min, max);
  }

  static String? _date(Object? v) {
    if (v is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(v.trim())) return null;
    final d = DateTime.tryParse(v.trim());
    return d == null ? null : AppTime.isoDate(d);
  }

  static String? _time(Object? v) {
    final m = v is String ? RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(v.trim()) : null;
    if (m == null) return null;
    final h = int.parse(m[1]!);
    final min = int.parse(m[2]!);
    return h > 23 || min > 59 ? null : AppTime.isoTime(h, min);
  }

  /// Matches enum values ignoring case, spaces, hyphens and underscores ("Full time" -> fullTime).
  static String? _enum(Object? v, List<String> allowed) {
    if (v is! String) return null;
    String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[\s_\-]'), '');
    final want = norm(v);
    return allowed.where((a) => norm(a) == want).firstOrNull;
  }
}
