import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/config.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../services/ros_controller.dart';
import 'panel.dart';

class CameraPanel extends StatelessWidget {
  const CameraPanel({super.key});

  String _stamp(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)}  ${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final ros = context.read<RosController>();
    return Panel(
      title: 'Camera',
      trailing: SizedBox(
        height: 34,
        child: ValueListenableBuilder<CameraSource>(
          valueListenable: ros.cameraSource,
          builder: (_, src, __) => SegmentedButton<CameraSource>(
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            segments: const [
              ButtonSegment(
                  value: CameraSource.annotated, label: Text('YOLO view')),
              ButtonSegment(value: CameraSource.raw, label: Text('Raw camera')),
              ButtonSegment(
                  value: CameraSource.robot, label: Text('Robot view')),
            ],
            selected: {src},
            onSelectionChanged: (s) => ros.setCameraSource(s.first),
          ),
        ),
      ),
      child: Container(
        color: const Color(0xFF16222E),
        child: ValueListenableBuilder<Uint8List?>(
          valueListenable: ros.frame,
          builder: (_, bytes, __) {
            return Stack(
              fit: StackFit.expand,
              children: [
                if (bytes == null)
                  ValueListenableBuilder<CameraSource>(
                    valueListenable: ros.cameraSource,
                    builder: (_, src, __) => EmptyState(
                      icon: Icons.videocam_off_outlined,
                      message: src == CameraSource.annotated
                          ? 'No YOLO frames yet. Connect, then start the world and yolo_node.'
                          : src == CameraSource.robot
                              ? 'No robot frames yet. Check the robot camera topic.'
                              : 'No raw frames yet. The raw view needs the cam_compress node running.',
                    ),
                  )
                else
                  Image.memory(
                    bytes,
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                    errorBuilder: (_, __, ___) => const EmptyState(
                      icon: Icons.broken_image_outlined,
                      message: 'Received a frame that could not be decoded.',
                    ),
                  ),
                // Viewfinder corners
                const IgnorePointer(child: CustomPaint(painter: _Brackets())),
                // Top-left: live state
                Positioned(
                  left: 22,
                  top: 22,
                  child: ValueListenableBuilder<bool>(
                    valueListenable: ros.live,
                    builder: (_, live, __) => _Chip(
                      color: live ? AppColors.red : AppColors.muted,
                      label: live ? 'LIVE' : 'NO SIGNAL',
                    ),
                  ),
                ),
                // Top-right: fps
                Positioned(
                  right: 22,
                  top: 22,
                  child: ValueListenableBuilder<int>(
                    valueListenable: ros.fps,
                    builder: (_, f, __) => _Chip(label: '$f FPS'),
                  ),
                ),
                // Bottom-left: topic + time
                Positioned(
                  left: 22,
                  bottom: 20,
                  child: ValueListenableBuilder<CameraSource>(
                    valueListenable: ros.cameraSource,
                    builder: (_, src, __) =>
                        ValueListenableBuilder<DateTime>(
                      valueListenable: ros.tick,
                      builder: (_, t, __) => Text(
                        '${src == CameraSource.annotated ? Topics.cameraAnnotated : src == CameraSource.robot ? Topics.cameraRobot : Topics.cameraRaw}\n${_stamp(t)}',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                          height: 1.4,
                          shadows: [Shadow(blurRadius: 4, color: Colors.black)],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final String label;
  final Color? color;
  const _Chip({required this.label, this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.55),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (color != null) ...[
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _Brackets extends CustomPainter {
  const _Brackets();

  @override
  void paint(Canvas c, Size s) {
    final p = Paint()
      ..color = Colors.white.withOpacity(0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    const inset = 12.0, len = 22.0;
    final l = inset, t = inset, r = s.width - inset, b = s.height - inset;
    void corner(double x, double y, double dx, double dy) {
      c.drawLine(Offset(x, y), Offset(x + dx * len, y), p);
      c.drawLine(Offset(x, y), Offset(x, y + dy * len), p);
    }

    corner(l, t, 1, 1);
    corner(r, t, -1, 1);
    corner(l, b, 1, -1);
    corner(r, b, -1, -1);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}
