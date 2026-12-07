import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:scanner_app/app.dart';
import 'package:scanner_app/core/di/injection_container.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Trava a orientacao em retrato para alinhar o preview da camera e os vertices do documento.
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
  ]);

  await initDependencies();

  runApp(const ScannerApp());
}
