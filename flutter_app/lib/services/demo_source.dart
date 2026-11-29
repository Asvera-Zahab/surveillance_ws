import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../models/models.dart';
import 'ros_controller.dart';

/// Simulated robot data so the app can be built and tested without ROS.
/// Room: 10 m x 10 m, x and y from -5 to 5, like the Gazebo world.
class DemoSource {
  final RosController c;
  DemoSource(this.c);

  Timer? _timer;
  bool _rendering = false;
  double _t = 0;

  // Robot
  double x = -3.2, y = -3.2, yaw = 0.8;
  double? _gx, _gy;
  double _v = 0, _w = 0;
  DateTime _cmdAt = DateTime(2000);

  // Person walking in a circle
  double _pa = 0;
  String _label = 'Walking';

  static final _boxes = [
    Rect.fromLTRB(-2.6, 1.6, -1.4, 2.8),
    Rect.fromLTRB(1.4, -2.8, 2.6, -1.6),
  ];

  void start() {
    c.feedMap(_buildMap());
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) => _step());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  // Called by the controller instead of publishing to ROS.
  void setGoal(double gx, double gy) {
    _gx = gx;
    _gy = gy;
  }

  void setPose(double nx, double ny, double nyaw) {
    x = nx.clamp(-4.5, 4.5).toDouble();
    y = ny.clamp(-4.5, 4.5).toDouble();
    yaw = nyaw;
  }

  void setVelocity(double v, double w) {
    _v = v;
    _w = w;
    _cmdAt = DateTime.now();
    if ((v != 0 || w != 0) && _gx != null) _clearGoal();
  }

  // ------------------------------------------------------------- simulation

  void _step() {
    const dt = 0.1;
    _t += dt;

    // 20 s loop: walk, stay, run, walk
    final phase = _t % 20;
    double speed;
    if (phase < 9) {
      _label = 'Walking';
      speed = 0.5;
    } else if (phase < 13) {
      _label = 'Staying';
      speed = 0;
    } else if (phase < 17) {
      _label = 'Running';
      speed = 1.9;
    } else {
      _label = 'Walking';
      speed = 0.5;
    }
    _pa += speed / 1.7 * dt;
    c.feedActivity(_label);

    _moveRobot(dt);
    c.pose.value = RobotPose(x, y, yaw);

    if (!_rendering) _renderFrame();
  }

  double _wrap(double a) {
    while (a > math.pi) {
      a -= 2 * math.pi;
    }
    while (a < -math.pi) {
      a += 2 * math.pi;
    }
    return a;
  }

  void _moveRobot(double dt) {
    final gx = _gx, gy = _gy;
    if (gx != null && gy != null) {
      final dx = gx - x, dy = gy - y;
      final dist = math.sqrt(dx * dx + dy * dy);
      if (dist < 0.12) {
        _clearGoal();
        return;
      }
      final err = _wrap(math.atan2(dy, dx) - yaw);
      final turn = err.clamp(-1.5 * dt, 1.5 * dt).toDouble();
      yaw = _wrap(yaw + turn);
      if (err.abs() < 0.5) {
        x += math.cos(yaw) * 0.4 * dt;
        y += math.sin(yaw) * 0.4 * dt;
      }
      _publishPath(gx, gy);
    } else if (DateTime.now().difference(_cmdAt).inMilliseconds < 300) {
      yaw = _wrap(yaw + _w * dt);
      x += math.cos(yaw) * _v * dt;
      y += math.sin(yaw) * _v * dt;
    }
    x = x.clamp(-4.5, 4.5).toDouble();
    y = y.clamp(-4.5, 4.5).toDouble();
  }

  void _publishPath(double gx, double gy) {
    final plan = <Offset>[];
    final smooth = <Offset>[];
    final dx = gx - x, dy = gy - y;
    final len = math.sqrt(dx * dx + dy * dy);
    final nx = len == 0 ? 0.0 : -dy / len;
    final ny = len == 0 ? 0.0 : dx / len;
    for (var i = 0; i <= 20; i++) {
      final f = i / 20;
      final bx = x + dx * f, by = y + dy * f;
      plan.add(Offset(bx, by));
      final bow = math.sin(math.pi * f) * 0.15;
      smooth.add(Offset(bx + nx * bow, by + ny * bow));
    }
    c.plan.value = plan;
    c.smoothPath.value = smooth;
  }

  void _clearGoal() {
    _gx = null;
    _gy = null;
    c.plan.value = const [];
    c.smoothPath.value = const [];
    c.goal.value = null;
  }

  // -------------------------------------------------------------------- map

  Map<String, dynamic> _buildMap() {
    const n = 200;
    const res = 0.05;
    const origin = -5.0;
    final data = List<int>.filled(n * n, 0);
    for (var r = 0; r < n; r++) {
      for (var col = 0; col < n; col++) {
        final wx = origin + (col + 0.5) * res;
        final wy = origin + (r + 0.5) * res;
        var occ = r < 3 || r >= n - 3 || col < 3 || col >= n - 3;
        for (final b in _boxes) {
          if (b.contains(Offset(wx, wy))) occ = true;
        }
        if (occ) data[r * n + col] = 100;
      }
    }
    return {
      'info': {
        'width': n,
        'height': n,
        'resolution': res,
        'origin': {
          'position': {'x': origin, 'y': origin},
        },
      },
      'data': data,
    };
  }

  // ----------------------------------------------------------------- camera

  Future<void> _renderFrame() async {
    _rendering = true;
    try {
      const w = 640.0, h = 480.0, s = 48.0;
      double px(double m) => 80 + (m + 5) * s;
      double py(double m) => h - (m + 5) * s;

      final rec = ui.PictureRecorder();
      final cv = Canvas(rec);
      cv.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = const Color(0xFF1E2833));
      final room = Rect.fromLTRB(px(-5), py(5), px(5), py(-5));
      cv.drawRect(room, Paint()..color = const Color(0xFF2B3744));

      final grid = Paint()
        ..color = const Color(0x14FFFFFF)
        ..strokeWidth = 1;
      for (var m = -4; m <= 4; m++) {
        cv.drawLine(Offset(px(m.toDouble()), room.top),
            Offset(px(m.toDouble()), room.bottom), grid);
        cv.drawLine(Offset(room.left, py(m.toDouble())),
            Offset(room.right, py(m.toDouble())), grid);
      }
      cv.drawRect(
        room,
        Paint()
          ..color = const Color(0xFF55687A)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6,
      );
      for (final b in _boxes) {
        cv.drawRect(
          Rect.fromLTRB(px(b.left), py(b.bottom), px(b.right), py(b.top)),
          Paint()..color = const Color(0xFF4A5B6B),
        );
      }

      // Robot
      final rc = Offset(px(x), py(y));
      cv.drawCircle(rc, 0.2 * s, Paint()..color = AppColors.teal);
      cv.drawLine(
        rc,
        rc + Offset(math.cos(yaw), -math.sin(yaw)) * (0.35 * s),
        Paint()
          ..color = Colors.white
          ..strokeWidth = 3,
      );

      // Person with a detection box
      final pc = Offset(px(1.7 * math.cos(_pa)), py(1.7 * math.sin(_pa)));
      final color = AppColors.forActivity(_label);
      cv.drawCircle(pc, 0.18 * s, Paint()..color = color);
      final box = Rect.fromCenter(center: pc, width: 0.7 * s, height: 0.9 * s);
      cv.drawRect(
        box,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      _text(cv, 'person 0.91  $_label', Offset(box.left, box.top - 18), 13, color);
      _text(cv, 'DEMO SOURCE (simulated)', const Offset(92, 14), 12, Colors.white54);

      final img = await rec.endRecording().toImage(w.toInt(), h.toInt());
      final bd = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      if (bd != null && _timer != null) {
        c.feedFrame(bd.buffer.asUint8List());
      }
    } finally {
      _rendering = false;
    }
  }

  void _text(Canvas cv, String text, Offset at, double size, Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
            color: color, fontSize: size, fontWeight: FontWeight.w600),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(cv, at);
  }
}
