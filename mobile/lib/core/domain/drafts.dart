import 'package:uuid/uuid.dart';

import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'snapshot.dart';

/// Payment drafts captured from notifications. A draft never counts as a transaction; confirming it creates exactly one
/// real transaction (deterministic id + SourceType/SourceId link, unique on the server).
abstract final class Drafts {
  static const _uuid = Uuid();

  /// The id of versions before 0.16.0. Two people with one bank account got the same id for the same payment, and a server
  /// shared by both refused the second draft and its transaction.
  static String earlierDraftId(String dedupeKey) => _uuid.v5(Namespace.url.value, 'core360:draft:$dedupeKey');

  static Future<String> draftId(LocalStore store, String dedupeKey) =>
      store.recordId(EntityType.transactionDraft, 'draft:$dedupeKey', earlierId: earlierDraftId(dedupeKey));

  /// One grocery draft per week, so that the week's shopping becomes one transaction.
  static Future<String> groceryDraftId(LocalStore store, DateTime monday) {
    final week = 'fitness:grocery-draft:${AppTime.isoDate(monday)}';
    return store.recordId(EntityType.transactionDraft, week, earlierId: _uuid.v5(Namespace.url.value, 'core360:$week'));
  }

  static String transactionId(String draftId) => _uuid.v5(Namespace.url.value, 'core360:draft-tx:$draftId');

  static String _camel(String upperSnake) {
    final parts = upperSnake.toLowerCase().split('_');
    return parts.first + parts.skip(1).map((p) => p.isEmpty ? p : p[0].toUpperCase() + p.substring(1)).join();
  }

  /// Draft record from the Kotlin queue (parsed fields only), without an id.
  static Json fromNative(Map<Object?, Object?> m) => {
        'status': 'pending',
        'direction': m['direction'] as String,
        'kind': _camel(m['kind'] as String),
        'amountMinor': m['amountMinor'],
        'currency': 'INR',
        'merchant': m['merchant'],
        'occurredAtUtc': AppTime.isoUtc(DateTime.fromMillisecondsSinceEpoch(m['atMs'] as int, isUtc: true)),
        'sourceApp': m['sourceApp'],
        'dedupeKey': m['key'],
      };

  static String? _merchantKey(String? m) {
    if (m == null) return null;
    final base = m.toLowerCase().split('@').first.replaceAll(RegExp('[^a-z0-9 ]'), ' ').trim();
    return base.split(RegExp(r'\s+')).where((w) => w.length >= 2).firstOrNull;
  }

  /// Same payment seen twice (mirrors Kotlin DraftDedupe): same amount and direction within 10 minutes, compatible merchant.
  static bool isDuplicate(Json a, Json b) {
    if (a['amountMinor'] != b['amountMinor'] || a['direction'] != b['direction']) return false;
    final ta = a.utc('occurredAtUtc');
    final tb = b.utc('occurredAtUtc');
    if (ta == null || tb == null || ta.difference(tb).inMinutes.abs() > 10) return false;
    final x = _merchantKey(a['merchant'] as String?);
    final y = _merchantKey(b['merchant'] as String?);
    return x == null || y == null || x == y || x.startsWith(y) || y.startsWith(x);
  }

  static List<Json> pending(DataSnapshot s) => s[EntityType.transactionDraft].where((d) => d['status'] == 'pending').toList()
    ..sort((a, b) => b.str('occurredAtUtc').compareTo(a.str('occurredAtUtc')));

  /// Category: the one last used for this merchant, else Food & Dining for food orders, Salary for salary credits,
  /// Other Income for other credits. Null when nothing fits (the user picks).
  static String? suggestCategory(DataSnapshot s, Json draft) {
    final key = _merchantKey(draft['merchant'] as String?);
    final credit = draft['direction'] == 'credit';
    if (key != null) {
      final past = s[EntityType.transaction].where((t) => t['categoryId'] != null && _merchantKey(t['merchant'] as String?) == key && (t['transactionType'] == (credit ? 'income' : 'expense'))).toList()
        ..sort((a, b) => b.str('occurredAtUtc').compareTo(a.str('occurredAtUtc')));
      if (past.isNotEmpty) return past.first['categoryId'] as String;
    }
    String? byName(String name) => s[EntityType.financialCategory].where((c) => c['name'] == name).firstOrNull?.id;
    return switch (draft['kind']) {
      'foodDelivery' => byName('Food & Dining'),
      'income' => draft.integer('amountMinor') >= largeCreditMinor ? byName('Salary') : byName('Other Income'),
      'refund' => byName('Other Income'),
      _ => null,
    };
  }

  /// Credits at or above this (₹20,000) are treated as a payday.
  static const largeCreditMinor = 2000000;

  static bool isPayday(Json draft) => draft['direction'] == 'credit' && (draft['kind'] == 'income') && draft.integer('amountMinor') >= largeCreditMinor;

  static const defaultPaydayChecklist = ['Start this month\'s SIP / investments', 'Reset monthly budgets', 'Move savings to your savings goal', 'Pay credit card and bills'];

  /// Confirms a draft: creates the transaction (expense for debits, income for credits) and marks the draft confirmed.
  /// Food orders can also log a meal; a payday credit creates this month's customisable payday checklist (once).
  static Future<Json> confirm(LocalStore store, Json draft, {required String accountId, String? categoryId, bool logMeal = false, List<String>? paydayChecklist}) async {
    final credit = draft['direction'] == 'credit';
    final txId = transactionId(draft.id);
    final tx = await store.save(EntityType.transaction, {
      'id': txId,
      'transactionType': credit ? 'income' : 'expense',
      'status': 'cleared',
      'currency': draft.str('currency', 'INR'),
      'amountMinor': draft.integer('amountMinor'),
      'accountId': accountId,
      'categoryId': categoryId,
      'merchant': draft['merchant'],
      'occurredAtUtc': draft['occurredAtUtc'],
      'sourceType': 'TransactionDraft',
      'sourceId': draft.id,
      'notes': 'Captured from a payment notification',
    });
    await store.save(EntityType.transactionDraft, {...draft, 'status': 'confirmed', 'transactionId': txId});
    if (logMeal && draft['kind'] == 'foodDelivery') {
      final at = draft.utc('occurredAtUtc')!;
      await store.save(EntityType.healthRecord, {
        'id': _uuid.v5(Namespace.url.value, 'core360:draft-meal:${draft.id}'),
        'date': AppTime.isoDate(AppTime.dateOnly(AppTime.local(at))),
        'metric': 'meal',
        'value': 0,
        'unit': 'kcal',
        'startUtc': draft['occurredAtUtc'],
        'source': 'paymentNotification',
        'notes': 'Food order${draft['merchant'] == null ? '' : ': ${draft['merchant']}'}',
      });
    }
    if (isPayday(draft)) await ensurePaydayChecklist(store, draft.utc('occurredAtUtc')!, paydayChecklist ?? defaultPaydayChecklist);
    return tx;
  }

  static Future<void> dismiss(LocalStore store, Json draft) => store.save(EntityType.transactionDraft, {...draft, 'status': 'dismissed'});

  /// One payday checklist task per month, with the user's checklist items. Versions before 0.16 used an id made of the
  /// month alone, which a server shared by several accounts accepts only once.
  static Future<void> ensurePaydayChecklist(LocalStore store, DateTime atUtc, List<String> items) async {
    final local = AppTime.local(atUtc);
    final month = '${local.year}-${local.month.toString().padLeft(2, '0')}';
    final taskId = await store.scopedId('payday:$month');
    final legacyId = _uuid.v5(Namespace.url.value, 'core360:payday:$month');
    if (await store.get(EntityType.taskItem, taskId) != null || await store.get(EntityType.taskItem, legacyId) != null) return;
    await store.save(EntityType.taskItem, {
      'id': taskId,
      'title': 'Payday checklist – ${DateFmt.month(local)}',
      'description': 'Salary received. Work through your payday routine.',
      'status': 'todo',
      'priority': 'high',
      'kind': 'chore',
      'category': 'Finance',
      'tags': 'payday',
      'dueAtUtc': AppTime.isoUtc(AppTime.toUtc(DateTime(local.year, local.month, local.day, 21))),
      'sortOrder': 0,
    });
    for (final (i, text) in items.indexed) {
      await store.save(EntityType.taskChecklistItem, {
        'id': await store.scopedId('payday:$month:$i'),
        'taskId': taskId,
        'text': text,
        'isDone': false,
        'sortOrder': i,
      });
    }
  }

  /// Imports drafts handed over by the Kotlin queue: new drafts are added (duplicates skipped); a decision taken from
  /// the "add this payment?" notification is applied with the suggested category and default account.
  static Future<int> importNative(LocalStore store, List<Map<Object?, Object?>> queued, {required String? defaultAccountId, required DataSnapshot Function() snapshot, List<String>? paydayChecklist}) async {
    var added = 0;
    for (final m in queued) {
      final incoming = {...fromNative(m), 'id': await draftId(store, m['key'] as String)};
      final existing = await store.get(EntityType.transactionDraft, incoming['id'] as String);
      Json draft;
      if (existing == null) {
        final all = await store.all(EntityType.transactionDraft);
        if (all.any((d) => isDuplicate(d, incoming))) continue;
        draft = await store.save(EntityType.transactionDraft, incoming);
        added++;
      } else {
        draft = existing['merchant'] == null && incoming['merchant'] != null ? await store.save(EntityType.transactionDraft, {...existing, 'merchant': incoming['merchant']}) : existing;
      }
      if (draft['status'] != 'pending') continue;
      switch (m['decision']) {
        case 'confirm' when defaultAccountId != null:
          await confirm(store, draft, accountId: defaultAccountId, categoryId: suggestCategory(snapshot(), draft), paydayChecklist: paydayChecklist);
        case 'dismiss':
          await dismiss(store, draft);
      }
    }
    return added;
  }
}
