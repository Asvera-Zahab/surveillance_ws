import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/config.dart';
import '../core/theme.dart';
import '../services/ros_controller.dart';
import 'panel.dart';

/// Numbers and waypoints for the current plan and smoothed path.
class PathPanel extends StatelessWidget {
  const PathPanel({super.key});

  double _length(List<Offset> p) {
    var d = 0.0;
    for (var i = 1; i < p.length; i++) {
      d += (p[i] - p[i - 1]).distance;
    }
    return d;
  }

  Widget _row(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            SizedBox(
              width: 110,
              child: Text(k,
                  style:
                      const TextStyle(color: AppColors.muted, fontSize: 13)),
            ),
            Expanded(child: Text(v, style: const TextStyle(fontSize: 13))),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final ros = context.read<RosController>();
    return Panel(
      title: 'Path',
      trailing: const Text('${Topics.plan}, ${Topics.smoothPath}',
          style: TextStyle(fontSize: 12, color: AppColors.muted)),
      child: AnimatedBuilder(
        animation:
            Listenable.merge([ros.plan, ros.smoothPath, ros.goal, ros.pose]),
        builder: (_, __) {
          final plan = ros.plan.value;
          final smooth = ros.smoothPath.value;
          final goal = ros.goal.value;
          final pose = ros.pose.value;
          String distToGoal = '-';
          if (goal != null && pose != null) {
            final dx = goal.x - pose.x, dy = goal.y - pose.y;
            distToGoal = '${math.sqrt(dx * dx + dy * dy).toStringAsFixed(2)} m';
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    _row(
                        'Robot',
                        pose == null
                            ? 'unknown'
                            : 'x ${pose.x.toStringAsFixed(2)}, y ${pose.y.toStringAsFixed(2)}'),
                    _row(
                        'Goal',
                        goal == null
                            ? 'none'
                            : 'x ${goal.x.toStringAsFixed(2)}, y ${goal.y.toStringAsFixed(2)}, ${(goal.yaw * 180 / math.pi).toStringAsFixed(0)} deg'),
                    _row('Distance to goal', distToGoal),
                    _row('Plan',
                        '${plan.length} points, ${_length(plan).toStringAsFixed(2)} m'),
                    _row('Smoothed',
                        '${smooth.length} points, ${_length(smooth).toStringAsFixed(2)} m'),
                  ],
                ),
              ),
              const Divider(height: 1, color: AppColors.line),
              const Padding(
                padding: EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: Text('Waypoints (smoothed path)',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
              ),
              Expanded(
                child: smooth.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text(
                          'No path yet. Click the map or send a goal.',
                          style: TextStyle(color: AppColors.muted),
                        ),
                      )
                    : ListView.builder(
                        itemCount: smooth.length,
                        itemBuilder: (_, i) => Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 2),
                          child: Text(
                            '#${i + 1}   (${smooth[i].dx.toStringAsFixed(2)}, ${smooth[i].dy.toStringAsFixed(2)})',
                            style: const TextStyle(
                                fontSize: 12, color: AppColors.muted),
                          ),
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
