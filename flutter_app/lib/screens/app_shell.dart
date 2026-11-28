import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../services/launcher_controller.dart';
import '../widgets/connection_bar.dart';
import 'activity_page.dart';
import 'camera_page.dart';
import 'dashboard_page.dart';
import 'diagnostics_page.dart';
import 'launcher_page.dart';
import 'map_page.dart';

/// Top bar (connection) + left sidebar + the selected page.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    // When the window is closed, stop any ROS processes this app started.
    _life = AppLifecycleListener(onExitRequested: () async {
      await context.read<LauncherController>().stopAll();
      return AppExitResponse.exit;
    });
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  static const _pages = <Widget>[
    DashboardPage(),
    CameraPage(),
    MapPage(),
    ActivityPage(),
    LauncherPage(),
    DiagnosticsPage(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          const ConnectionBar(),
          Expanded(
            child: Row(
              children: [
                NavigationRail(
                  selectedIndex: _index,
                  onDestinationSelected: (i) => setState(() => _index = i),
                  labelType: NavigationRailLabelType.all,
                  backgroundColor: Colors.white,
                  indicatorColor: AppColors.teal.withOpacity(0.15),
                  selectedIconTheme:
                      const IconThemeData(color: AppColors.teal),
                  selectedLabelTextStyle: const TextStyle(
                      color: AppColors.teal,
                      fontWeight: FontWeight.w600,
                      fontSize: 12),
                  unselectedLabelTextStyle:
                      const TextStyle(color: AppColors.muted, fontSize: 12),
                  destinations: const [
                    NavigationRailDestination(
                      icon: Icon(Icons.dashboard_outlined),
                      selectedIcon: Icon(Icons.dashboard),
                      label: Text('Dashboard'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.videocam_outlined),
                      selectedIcon: Icon(Icons.videocam),
                      label: Text('Camera'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.map_outlined),
                      selectedIcon: Icon(Icons.map),
                      label: Text('Map'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.groups_outlined),
                      selectedIcon: Icon(Icons.groups),
                      label: Text('People'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.rocket_launch_outlined),
                      selectedIcon: Icon(Icons.rocket_launch),
                      label: Text('Launcher'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.fact_check_outlined),
                      selectedIcon: Icon(Icons.fact_check),
                      label: Text('Check'),
                    ),
                  ],
                ),
                const VerticalDivider(width: 1, color: AppColors.line),
                Expanded(child: _pages[_index]),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
