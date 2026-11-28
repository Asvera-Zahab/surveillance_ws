import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../models/models.dart';
import '../services/ros_controller.dart';
import 'panel.dart';

/// Converts between map (world, metres) and canvas (pixel) coordinates.
class MapTransform {
  final MapData m;
  late final double scale;
  late final double offX;
  late final double offY;

  MapTransform(Size s, this.m) {
    scale = math.max(
        0.0001, math.min(s.width / m.width, s.height / m.height));
    offX = (s.width - m.width * scale) / 2;
    offY = (s.height - m.height * scale) / 2;
  }

  Offset toPx(double x, double y) {
    final col = (x - m.originX) / m.resolution;
    final row = (y - m.originY) / m.resolution;
    return Offset(offX + col * scale, offY + (m.height - row) * scale);
  }

  Offset toWorld(Offset p) {
    final col = (p.dx - offX) / scale;
    final row = m.height - (p.dy - offY) / scale;
    return Offset(m.originX + col * m.resolution, m.originY + row * m.resolution);
  }

  bool contains(Offset p) =>
      p.dx >= offX &&
      p.dx <= offX + m.width * scale &&
      p.dy >= offY &&
      p.dy <= offY + m.height * scale;
}

class MapPanel extends StatefulWidget {
  const MapPanel({super.key});

  @override
  State<MapPanel> createState() => _MapPanelState();
}

class _MapPanelState extends State<MapPanel>
    with SingleTickerProviderStateMixin {
  Offset? _dragStart;
  Offset? _dragNow;

  // Drives the soft pulse ring around the robot.
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat();

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  Widget _pill(Widget child) => IgnorePointer(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.92),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppColors.line),
          ),
          child: child,
        ),
      );

  Widget _legendRow(Color c, String label, {bool dot = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: dot ? 10 : 16,
              height: dot ? 10 : 3,
              decoration: BoxDecoration(
                color: c,
                shape: dot ? BoxShape.circle : BoxShape.rectangle,
              ),
            ),
            const SizedBox(width: 8),
            Text(label, style: const TextStyle(fontSize: 12)),
          ],
        ),
      );

  Widget _readout(RosController ros) => ValueListenableBuilder<RobotPose?>(
        valueListenable: ros.pose,
        builder: (_, p, __) {
          final text = p == null
              ? 'Robot position unknown (waiting for /amcl_pose)'
              : 'x ${p.x.toStringAsFixed(2)} m    y ${p.y.toStringAsFixed(2)} m    heading ${(p.yaw * 180 / math.pi).toStringAsFixed(0)}°${ros.poseSource.value == 'odometry' ? '   (from odometry)' : ''}';
          return _pill(Text(text, style: const TextStyle(fontSize: 12)));
        },
      );

  @override
  Widget build(BuildContext context) {
    final ros = context.read<RosController>();
    return Panel(
      title: 'Map and navigation',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Click to set a goal, drag to set heading',
            style: TextStyle(fontSize: 12, color: AppColors.muted),
          ),
          IconButton(
            tooltip: 'Reload map from map_server',
            icon: const Icon(Icons.refresh, size: 20),
            onPressed: () async {
              final ok = await ros.reloadMap();
              if (!ok && mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                  content: Text(
                      'No map available. Connect first, and start Map server in the Launcher.'),
                ));
              }
            },
          ),
        ],
      ),
      child: Container(
        color: const Color(0xFFF6F8FA),
        child: ValueListenableBuilder<MapData?>(
          valueListenable: ros.map,
          builder: (_, map, __) {
            if (map == null) {
              return const EmptyState(
                icon: Icons.map_outlined,
                message:
                    'No map received yet. Start "Map server" in the Launcher (it needs maps/surveillance_map.yaml), connect, then press the reload button above.',
              );
            }
            return LayoutBuilder(builder: (context, box) {
              final size = Size(box.maxWidth, box.maxHeight);
              final tx = MapTransform(size, map);

              void sendFrom(Offset startPx, Offset endPx) {
                if (!tx.contains(startPx)) return;
                final w = tx.toWorld(startPx);
                var yaw = 0.0;
                final d = endPx - startPx;
                if (d.distance > 8) yaw = math.atan2(-d.dy, d.dx);
                ros.sendGoal(w.dx, w.dy, yaw);
              }

              return Stack(
                children: [
                  Positioned.fill(
                    child: MouseRegion(
                      cursor: SystemMouseCursors.precise,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (d) =>
                            sendFrom(d.localPosition, d.localPosition),
                        onPanStart: (d) => setState(() {
                          _dragStart = d.localPosition;
                          _dragNow = d.localPosition;
                        }),
                        onPanUpdate: (d) =>
                            setState(() => _dragNow = d.localPosition),
                        onPanEnd: (_) {
                          if (_dragStart != null && _dragNow != null) {
                            sendFrom(_dragStart!, _dragNow!);
                          }
                          setState(() {
                            _dragStart = null;
                            _dragNow = null;
                          });
                        },
                        child: AnimatedBuilder(
                          animation: Listenable.merge([
                            ros.pose,
                            ros.plan,
                            ros.smoothPath,
                            ros.goal,
                            _pulse,
                          ]),
                          builder: (_, __) => CustomPaint(
                            size: size,
                            painter: _MapPainter(
                              tx: tx,
                              pose: ros.pose.value,
                              plan: ros.plan.value,
                              smooth: ros.smoothPath.value,
                              goal: ros.goal.value,
                              dragStart: _dragStart,
                              dragNow: _dragNow,
                              t: _pulse.value,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    right: 10,
                    top: 10,
                    child: _pill(Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _legendRow(AppColors.teal, 'Robot', dot: true),
                        _legendRow(AppColors.muted, 'Plan'),
                        _legendRow(AppColors.amber, 'Smoothed path'),
                        _legendRow(AppColors.red, 'Goal', dot: true),
                      ],
                    )),
                  ),
                  Positioned(left: 10, bottom: 10, child: _readout(ros)),
                ],
              );
            });
          },
        ),
      ),
    );
  }
}

class _MapPainter extends CustomPainter {
  final MapTransform tx;
  final RobotPose? pose;
  final List<Offset> plan;
  final List<Offset> smooth;
  final GoalPose? goal;
  final Offset? dragStart;
  final Offset? dragNow;
  final double t;

  _MapPainter({
    required this.tx,
    required this.pose,
    required this.plan,
    required this.smooth,
    required this.goal,
    required this.dragStart,
    required this.dragNow,
    required this.t,
  });

  void _polyline(Canvas c, List<Offset> pts, Paint p) {
    if (pts.length < 2) return;
    final path = Path();
    final first = tx.toPx(pts.first.dx, pts.first.dy);
    path.moveTo(first.dx, first.dy);
    for (final q in pts.skip(1)) {
      final o = tx.toPx(q.dx, q.dy);
      path.lineTo(o.dx, o.dy);
    }
    c.drawPath(path, p);
  }

  void _arrow(Canvas c, Offset from, double yaw, double len, Paint p) {
    final to = from + Offset(math.cos(yaw), -math.sin(yaw)) * len;
    c.drawLine(from, to, p);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final m = tx.m;
    final dst =
        Rect.fromLTWH(tx.offX, tx.offY, m.width * tx.scale, m.height * tx.scale);

    // Soft frame behind the map so it reads as a floor plan.
    canvas.drawRRect(
      RRect.fromRectAndRadius(dst.inflate(3), const Radius.circular(4)),
      Paint()..color = AppColors.line,
    );
    canvas.drawImageRect(
      m.image,
      Rect.fromLTWH(0, 0, m.width.toDouble(), m.height.toDouble()),
      dst,
      Paint()..filterQuality = FilterQuality.none,
    );

    _polyline(
      canvas,
      plan,
      Paint()
        ..color = AppColors.muted
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    _polyline(
      canvas,
      smooth,
      Paint()
        ..color = AppColors.amber
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );

    final g = goal;
    if (g != null) {
      final p = tx.toPx(g.x, g.y);
      final paint = Paint()
        ..color = AppColors.red
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5;
      canvas.drawCircle(p, 8, paint);
      canvas.drawCircle(p, 3, Paint()..color = AppColors.red);
      _arrow(canvas, p, g.yaw, 22, paint);
    }

    if (dragStart != null && dragNow != null) {
      final paint = Paint()
        ..color = AppColors.red.withOpacity(0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      canvas.drawCircle(dragStart!, 8, paint);
      canvas.drawLine(dragStart!, dragNow!, paint);
    }

    final r = pose;
    if (r != null) {
      final p = tx.toPx(r.x, r.y);
      // Pulse ring
      canvas.drawCircle(
        p,
        9 + t * 16,
        Paint()..color = AppColors.teal.withOpacity((1 - t) * 0.35),
      );
      canvas.drawCircle(p, 9, Paint()..color = Colors.white);
      canvas.drawCircle(p, 7, Paint()..color = AppColors.teal);
      _arrow(
        canvas,
        p,
        r.yaw,
        20,
        Paint()
          ..color = AppColors.teal
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MapPainter old) => true;
}
