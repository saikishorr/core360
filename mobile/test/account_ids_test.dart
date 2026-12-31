import 'dart:convert';
import 'dart:io';

import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/drafts.dart';
import 'package:core360/core/domain/signals_model.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/utils/json.dart';
import 'package:core360/features/onboarding/starter_import.dart';
import 'package:core360/features/revision/revision_import.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// A server refuses a record whose id another account already uses. Ids that are derived from a name or a date must therefore
/// differ between accounts, but stay the same when one account repeats the step.
void main() {
  setUpAll(AppTime.init);

  final starter = File('assets/starter/core360-starter-template.json').readAsStringSync();
  final revision = jsonEncode({
    'format': 'core360-revision',
    'decks': [
      {'name': 'Linux', 'mode': 'general', 'cards': [{'question': 'What does chmod do?', 'answer': 'Changes permissions'}]},
    ],
  });
  final monday = DateTime(2026, 3, 9);
  final payment = <Object?, Object?>{'key': 'DEBIT:45000:1:swiggy', 'amountMinor': 45000, 'direction': 'debit', 'merchant': 'Swiggy', 'kind': 'FOOD_DELIVERY', 'atMs': DateTime.utc(2026, 3, 11, 9).millisecondsSinceEpoch, 'sourceApp': 'x', 'decision': 'confirm'};
  final signals = <Object?, Object?>{'date': '2026-03-11', 'unlockCount': 30};

  Future<LocalStore> device(String? account) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    if (account != null) await db.setValue(LocalStore.ownerKey, account);
    return LocalStore(db);
  }

  /// Every step that derives ids, as a second person with the same file and the same bank account would do it.
  Future<void> everything(LocalStore store) async {
    await StarterImport.run(store, starter, today: DateTime(2026, 3, 11));
    await RevisionImport.run(store, revision);
    await Drafts.importNative(store, [payment], defaultAccountId: 'cash', snapshot: () => DataSnapshot(const {}));
    await store.save(EntityType.transactionDraft, {'id': await Drafts.groceryDraftId(store, monday), 'status': 'pending', 'direction': 'debit', 'kind': 'payment', 'amountMinor': 90000, 'occurredAtUtc': '2026-03-09T05:00:00.000Z'});
    await SignalModel.importDays(store, [signals]);
  }

  Future<Map<String, String>> ids(LocalStore store) async => {
        for (final type in EntityType.values)
          for (final r in await store.all(type)) r.id: type.typeName,
      };

  test('two accounts never get the same id', () async {
    final first = await device('11111111-1111-4111-8111-111111111111'), second = await device('22222222-2222-4222-8222-222222222222');
    await everything(first);
    await everything(second);
    final a = await ids(first), b = await ids(second);
    expect(a.length, greaterThan(20));
    expect(b.length, a.length);
    expect(a.values.toSet(), containsAll(['Habit', 'ReviewCard', 'TransactionDraft', 'Transaction', 'SignalDay']));
    expect({for (final id in a.keys) if (b.containsKey(id)) '$id ${a[id]}'}, isEmpty);
  });

  test('the same account gets the same ids on every device, and a repeated step adds nothing', () async {
    const account = '11111111-1111-4111-8111-111111111111';
    final phone = await device(account), tablet = await device(account);
    await everything(phone);
    final before = await ids(phone);
    await everything(phone);
    expect(await ids(phone), before);
    await everything(tablet);
    // Change logs of imported records are made by the hooks and are not derived.
    expect((await ids(tablet)).keys.toSet().intersection(before.keys.toSet()).length, greaterThan(before.length * 0.8));
  });

  test('records from the time before signing in and from earlier versions keep their ids', () async {
    final store = await device(null);
    await everything(store);
    final before = await ids(store);
    await store.db.setValue(LocalStore.ownerKey, '11111111-1111-4111-8111-111111111111');
    await everything(store);
    expect(await ids(store), before);

    final old = await device('11111111-1111-4111-8111-111111111111');
    await old.save(EntityType.transactionDraft, {...Drafts.fromNative(payment), 'id': Drafts.earlierDraftId('DEBIT:45000:1:swiggy'), 'status': 'dismissed'});
    await old.save(EntityType.signalDay, {'id': SignalModel.earlierDayId('2026-03-11'), 'date': '2026-03-11', 'unlockCount': 12});
    await Drafts.importNative(old, [payment], defaultAccountId: 'cash', snapshot: () => DataSnapshot(const {}));
    await SignalModel.importDays(old, [signals]);
    expect((await old.all(EntityType.transactionDraft)).single['status'], 'dismissed', reason: 'an old decision stays');
    expect(await old.all(EntityType.transaction), isEmpty);
    final day = (await old.all(EntityType.signalDay)).single;
    expect((day.id, day['unlockCount']), (SignalModel.earlierDayId('2026-03-11'), 30));
  });

  test('a record that was refused because of its id can be deleted and added again', () async {
    final store = await device('22222222-2222-4222-8222-222222222222');
    final earlier = Drafts.earlierDraftId('k');
    Future<String> id() => Drafts.draftId(store, 'k');
    await store.save(EntityType.transaction, {'id': earlier, 'title': 'other type'});
    expect(await id(), isNot(earlier), reason: 'the same id of another record type does not count');

    await store.setDeviceOnly(EntityType.transactionDraft, false);
    await store.save(EntityType.transactionDraft, {...Drafts.fromNative(payment), 'id': earlier});
    expect(await id(), earlier);
    await store.db.update(store.db.outbox).write(const OutboxCompanion(attempts: Value(1))); // sent, and refused
    await store.remove(EntityType.transactionDraft, earlier);
    expect(await store.getWithDeleted(EntityType.transactionDraft, earlier), isNotNull);
    final fresh = await id();
    expect(fresh, isNot(earlier));

    // Once the server has accepted a record, its id stays, also after deleting it.
    await store.markSynced(EntityType.transactionDraft, earlier, 3);
    expect(await id(), earlier);
  });
}
