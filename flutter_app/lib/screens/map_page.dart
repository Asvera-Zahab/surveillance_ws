import 'package:flutter/material.dart';

import '../widgets/goal_panel.dart';
import '../widgets/map_panel.dart';
import '../widgets/path_panel.dart';

class MapPage extends StatelessWidget {
  const MapPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: MapPanel()),
          SizedBox(width: 14),
          SizedBox(
            width: 340,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: PathPanel()),
                SizedBox(height: 14),
                SizedBox(height: 260, child: GoalPanel()),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
