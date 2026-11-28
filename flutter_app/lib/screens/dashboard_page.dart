import 'package:flutter/material.dart';

import '../widgets/activity_panel.dart';
import '../widgets/camera_panel.dart';
import '../widgets/map_panel.dart';
import '../widgets/teleop_panel.dart';

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Expanded(
            flex: 5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: CameraPanel()),
                SizedBox(height: 14),
                SizedBox(height: 210, child: ActivityPanel()),
              ],
            ),
          ),
          const SizedBox(width: 14),
          const Expanded(
            flex: 4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: MapPanel()),
                SizedBox(height: 14),
                SizedBox(height: 210, child: TeleopPanel()),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
