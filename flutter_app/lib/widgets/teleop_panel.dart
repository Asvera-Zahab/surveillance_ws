import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/config.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../services/ros_controller.dart';
import 'panel.dart';

/// Manual drive pad. Hold an arrow to move; release (or press the centre
/// button) to stop. Do not use while the MPC controller is publishing
/// /cmd_vel: both write to the same topic.
class TeleopPanel extends StatefulWidget {
  const TeleopPanel({super.key});

  @override
  State<TeleopPanel> createState() => _TeleopPanelState();
}

class _TeleopPanelState extends State<TeleopPanel> {
  Timer? _timer;
  double _linear = 0.15; // m/s
  double _angular = 0.6; // rad/s

  void _hold(RosController ros, double lSign, double aSign) {
    _timer?.cancel();
    void send() => ros.sendVelocity(lSign * _linear, aSign * _angular);
    send();
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) => send());
  }

  void _release(RosController ros) {
    _timer?.cancel();
    _timer = null;
    ros.stopRobot();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  static const double _b = 40; // button size

  Widget _gap() => const SizedBox(width: _b, height: _b);

  Widget _btn(RosController ros, IconData icon, double l, double a, bool on) {
    return Listener(
      onPointerDown: on ? (_) => _hold(ros, l, a) : null,
      onPointerUp: on ? (_) => _release(ros) : null,
      onPointerCancel: on ? (_) => _release(ros) : null,
      child: MouseRegion(
        cursor: on ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: Container(
          width: _b,
          height: _b,
          decoration: BoxDecoration(
            color: on ? AppColors.teal : AppColors.line,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: Colors.white),
        ),
      ),
    );
  }

  Widget _stopBtn(RosController ros, bool on) {
    return GestureDetector(
      onTap: on ? ros.stopRobot : null,
      child: Container(
        width: _b,
        height: _b,
        decoration: BoxDecoration(
          color: on ? AppColors.red : AppColors.line,
          shape: BoxShape.circle,
        ),
        child: const Icon(Icons.stop_rounded, color: Colors.white),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ros = context.read<RosController>();
    return Panel(
      title: 'Manual control',
      trailing: const Text(
        Topics.cmdVel,
        style: TextStyle(fontSize: 12, color: AppColors.muted),
      ),
      child: ValueListenableBuilder<LinkStatus>(
        valueListenable: ros.status,
        builder: (_, s, __) {
          final on = s == LinkStatus.connected;
          return Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                // Cross-shaped D-pad with Stop in the centre.
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(children: [
                      _gap(),
                      const SizedBox(width: 4),
                      _btn(ros, Icons.keyboard_arrow_up, 1, 0, on),
                      const SizedBox(width: 4),
                      _gap(),
                    ]),
                    const SizedBox(height: 4),
                    Row(children: [
                      _btn(ros, Icons.keyboard_arrow_left, 0, 1, on),
                      const SizedBox(width: 4),
                      _stopBtn(ros, on),
                      const SizedBox(width: 4),
                      _btn(ros, Icons.keyboard_arrow_right, 0, -1, on),
                    ]),
                    const SizedBox(height: 4),
                    Row(children: [
                      _gap(),
                      const SizedBox(width: 4),
                      _btn(ros, Icons.keyboard_arrow_down, -1, 0, on),
                      const SizedBox(width: 4),
                      _gap(),
                    ]),
                  ],
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _slider('Speed', _linear, 0.05, 0.4, 'm/s',
                          (v) => setState(() => _linear = v)),
                      _slider('Turn', _angular, 0.2, 1.5, 'rad/s',
                          (v) => setState(() => _angular = v)),
                      const SizedBox(height: 4),
                      Text(
                        on
                            ? 'Hold an arrow to drive. Release to stop.'
                            : 'Connect to enable the controls.',
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _slider(String label, double v, double min, double max, String unit,
      ValueChanged<double> onChanged) {
    return SizedBox(
      height: 34,
      child: Row(
        children: [
          SizedBox(width: 46, child: Text(label)),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3,
                overlayShape: SliderComponentShape.noOverlay,
              ),
              child: Slider(value: v, min: min, max: max, onChanged: onChanged),
            ),
          ),
          SizedBox(
            width: 76,
            child: Text('${v.toStringAsFixed(2)} $unit',
                style:
                    const TextStyle(fontSize: 12, color: AppColors.muted)),
          ),
        ],
      ),
    );
  }
}
