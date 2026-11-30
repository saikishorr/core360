import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';

import '../auth/token_storage.dart';
import '../db/app_database.dart';
import '../db/local_store.dart';
import '../documents/document_files.dart';
import '../network/api_client.dart';
import '../providers.dart';
import '../utils/formatters.dart';
import 'sync_engine.dart';
import '../../features/home_widgets/home_widget_sync.dart';
import '../../features/home_widgets/widget_data.dart';

const backgroundWidgetsTask = 'core360.widgets';

const backgroundSyncTask = 'core360.backgroundSync';

/// Entry point run by Android WorkManager / iOS BGTaskScheduler in a background isolate.
@pragma('vm:entry-point')
void backgroundSyncDispatcher() {
  Workmanager().executeTask((task, input) async {
    WidgetsFlutterBinding.ensureInitialized();
    AppTime.init();
    final secure = SecureStore();
    final db = AppDatabase.encrypted(await secure.databaseKey());
    try {
      await initialiseWidgetTime(db);
      await pushHomeWidgets(await widgetSnapshot(LocalStore(db)), db: db);
      if (task == backgroundWidgetsTask) return true;
      if (await db.getValue('session.mode') != SessionMode.signedIn.name) {
        return true;
      }
      final url = await db.getValue(ServerUrlNotifier.key);
      if (url == null || url.isEmpty) return true;
      final store = LocalStore(db);
      final api = ApiClient(
        baseUrl: url,
        tokens: TokenStorage(secure),
        onSessionExpired: () async {},
      );
      final files = DocumentFiles(db, store, api);
      final engine = SyncEngine(
        db: db,
        store: store,
        api: api,
        onStatus: (_) {},
        afterPush: files.uploadPending,
      );
      await engine.sync(force: true);
      engine.dispose();
      await pushHomeWidgets(await widgetSnapshot(store), db: db);
      return true;
    } on Object {
      return false; // WorkManager retries with backoff
    } finally {
      await db.close();
    }
  });
}

/// Registers a periodic background sync (every ~15 min, only with network). Safe to call repeatedly.
Future<void> registerBackgroundSync() async {
  try {
    await Workmanager().initialize(backgroundSyncDispatcher);
    await Workmanager().registerPeriodicTask(
      backgroundWidgetsTask,
      backgroundWidgetsTask,
      frequency: const Duration(minutes: 15),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
    await Workmanager().registerPeriodicTask(
      backgroundSyncTask,
      backgroundSyncTask,
      frequency: const Duration(minutes: 15),
      constraints: Constraints(
        networkType: NetworkType.connected,
        requiresBatteryNotLow: true,
      ),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
  } on Object {
    // Unsupported platform (tests, desktop) – foreground sync still works.
  }
}

Future<void> cancelBackgroundSync() async {
  try {
    await Workmanager().cancelByUniqueName(backgroundSyncTask);
  } on Object {
    // ignore
  }
}
