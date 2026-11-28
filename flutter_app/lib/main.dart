import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/theme.dart';
import 'screens/app_shell.dart';
import 'services/launcher_controller.dart';
import 'services/records_store.dart';
import 'services/ros_controller.dart';

void main() {
  runApp(const SurveillanceApp());
}

class SurveillanceApp extends StatelessWidget {
  const SurveillanceApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<RosController>(
          create: (_) => RosController(),
          dispose: (_, c) => c.dispose(),
        ),
        Provider<RecordsStore>(
          lazy: false, // start recording detections straight away
          create: (ctx) => RecordsStore(ctx.read<RosController>()),
          dispose: (_, s) => s.dispose(),
        ),
        Provider<LauncherController>(
          create: (ctx) => LauncherController(ctx.read<RosController>()),
          dispose: (_, l) => l.dispose(),
        ),
      ],
      child: MaterialApp(
        title: 'Surveillance Console',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: const AppShell(),
      ),
    );
  }
}
