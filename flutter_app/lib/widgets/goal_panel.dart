import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/config.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../services/ros_controller.dart';
import 'panel.dart';

/// Type a pose (x, y, heading) to send as a goal, or as the initial pose.
class GoalPanel extends StatefulWidget {
  const GoalPanel({super.key});

  @override
  State<GoalPanel> createState() => _GoalPanelState();
}

class _GoalPanelState extends State<GoalPanel> {
  final _x = TextEditingController(text: '2.0');
  final _y = TextEditingController(text: '1.0');
  final _h = TextEditingController(text: '0');

  @override
  void dispose() {
    _x.dispose();
    _y.dispose();
    _h.dispose();
    super.dispose();
  }

  Widget _field(TextEditingController c, String label) => Expanded(
        child: TextField(
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(
              decimal: true, signed: true),
          decoration: InputDecoration(labelText: label),
        ),
      );

  /// Returns [x, y, yaw in radians], or null (and shows a message).
  List<double>? _read() {
    final x = double.tryParse(_x.text.trim());
    final y = double.tryParse(_y.text.trim());
    final h = double.tryParse(_h.text.trim());
    if (x == null || y == null || h == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter numbers for x, y and heading.')),
      );
      return null;
    }
    return [x, y, h * math.pi / 180];
  }

  @override
  Widget build(BuildContext context) {
    final ros = context.read<RosController>();
    return Panel(
      title: 'Send pose',
      trailing: const Text('${Topics.goalPose}, ${Topics.initialPose}',
          style: TextStyle(fontSize: 12, color: AppColors.muted)),
      child: ValueListenableBuilder<LinkStatus>(
        valueListenable: ros.status,
        builder: (_, s, __) {
          final on = s == LinkStatus.connected;
          return Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  _field(_x, 'x (m)'),
                  const SizedBox(width: 8),
                  _field(_y, 'y (m)'),
                  const SizedBox(width: 8),
                  _field(_h, 'heading (deg)'),
                ]),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: on
                          ? () {
                              final v = _read();
                              if (v != null) ros.sendGoal(v[0], v[1], v[2]);
                            }
                          : null,
                      icon: const Icon(Icons.flag_outlined),
                      label: const Text('Send goal'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                          backgroundColor: AppColors.red),
                      onPressed: on ? ros.stopRobot : null,
                      icon: const Icon(Icons.stop_circle_outlined),
                      label: const Text('Stop robot'),
                    ),
                  ),
                ]),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: on
                      ? () {
                          final v = _read();
                          if (v != null) ros.sendInitialPose(v[0], v[1], v[2]);
                        }
                      : null,
                  icon: const Icon(Icons.my_location),
                  label: const Text('Set initial pose (for AMCL)'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
