import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:home_widget/home_widget.dart';

import 'app.dart';
import 'features/home_widgets/home_widget_sync.dart';
import 'core/auth/token_storage.dart';
import 'core/db/app_database.dart';
import 'core/network/trusted_roots.dart';
import 'core/providers.dart';
import 'core/db/local_store.dart';
import 'core/domain/fitness_seed.dart';
import 'core/utils/formatters.dart';
import 'features/media/music_handler.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AppTime.init();
  _trustLetsEncryptRoot();

  // The local database is encrypted with a random key held in the platform keystore.
  final secure = SecureStore();
  final db = AppDatabase.encrypted(await secure.databaseKey());
  await FitnessSeed.upgradeIllustrations(LocalStore(db), await db.getValue('fitness.seedNamespace') ?? '');
  // Signed-in devices do this after a sync, so workouts another device already added are not created twice.
  if (await db.getValue('session.mode') != SessionMode.signedIn.name) await FitnessSeed.addTimedRoutines(LocalStore(db));
  if (Platform.isAndroid) {
    await HomeWidget.registerInteractivityCallback(widgetInteractivity);
  }
  MusicHandler? music;
  if (Platform.isAndroid) {
    music = await AudioService.init<MusicHandler>(
      builder: () => MusicHandler(db),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.core360.core360.music',
        androidNotificationChannelName: 'Music playback',
        androidNotificationOngoing: false,
        androidStopForegroundOnPause: true,
        androidNotificationIcon: 'drawable/ic_stat_core360',
      ),
    );
    await music.restore();
  }

  runApp(
    ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db), musicHandlerProvider.overrideWithValue(music), secureStoreProvider.overrideWithValue(secure)],
      child: const Core360App(),
    ),
  );
}

/// Older Android versions (7.x) lack ISRG Root X1; add it so Let's Encrypt-secured servers are trusted.
void _trustLetsEncryptRoot() {
  try {
    SecurityContext.defaultContext.setTrustedCertificatesBytes(utf8.encode(isrgRootX1Pem));
  } on TlsException {
    // Already trusted by the platform (Android 7.1.1+): nothing to do.
  }
}
