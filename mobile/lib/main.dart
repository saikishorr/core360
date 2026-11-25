import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/auth/token_storage.dart';
import 'core/db/app_database.dart';
import 'core/network/trusted_roots.dart';
import 'core/providers.dart';
import 'core/utils/formatters.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AppTime.init();
  _trustLetsEncryptRoot();

  // The local database is encrypted with a random key held in the platform keystore.
  final secure = SecureStore();
  final db = AppDatabase.encrypted(await secure.databaseKey());

  runApp(ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(db),
      secureStoreProvider.overrideWithValue(secure),
    ],
    child: const Core360App(),
  ));
}

/// Older Android versions (7.x) lack ISRG Root X1; add it so Let's Encrypt-secured servers are trusted.
void _trustLetsEncryptRoot() {
  try {
    SecurityContext.defaultContext.setTrustedCertificatesBytes(utf8.encode(isrgRootX1Pem));
  } on TlsException {
    // Already trusted by the platform (Android 7.1.1+): nothing to do.
  }
}
