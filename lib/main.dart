import 'dart:async';

import 'package:teamflow/firebase_options.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'core/di/service_locator.dart';
import 'core/network/network_config.dart';
import 'core/storage/temporary_copies.dart';
import 'core/widgets/configuration_error_app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Sin una URL de backend valida no se inicializa nada que pueda hacer
  // requests: una build release mal configurada no cae en ningun backend.
  try {
    NetworkConfig.fromEnvironment();
  } on NetworkConfigException catch (error) {
    runApp(ConfigurationErrorApp(message: error.message));
    return;
  }

  await _initializeFirebaseSafely();

  await configureDependencies();

  // Las que no se llegaron a borrar porque la app se cerro antes.
  unawaited(sl<TemporaryCopies>().deletePickerLeftovers());

  runApp(const MyApp());
}

Future<void> _initializeFirebaseSafely() async {
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  } on UnsupportedError catch (error) {
    debugPrint('[FIREBASE] Firebase no configurado para esta plataforma: $error');
  }
}
