import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../core/config.dart';
import '../models/models.dart';
import 'demo_source.dart';
import 'rosbridge_service.dart';

/// Holds all live robot data as ValueNotifiers so each widget rebuilds
/// only when the data it shows changes.
class RosController {
  final RosbridgeService _ros = RosbridgeService();

  final status = ValueNotifier<LinkStatus>(LinkStatus.disconnected);
  final statusMessage = ValueNotifier<String>('Not connected');

  final frame = ValueNotifier<Uint8List?>(null);
  final activity = ValueNotifier<String?>(null);
  final history = ValueNotifier<List<ActivityEntry>>(const []);

  final map = ValueNotifier<MapData?>(null);
  final pose = ValueNotifier<RobotPose?>(null);
  final plan = ValueNotifier<List<ui.Offset>>(const []);
  final smoothPath = ValueNotifier<List<ui.Offset>>(const []);
  final goal = ValueNotifier<GoalPose?>(null);

  final cameraSource = ValueNotifier<CameraSource>(CameraSource.raw);
  final fps = ValueNotifier<int>(0);
  final live = ValueNotifier<bool>(false);
  final tick = ValueNotifier<DateTime>(DateTime.now());
  int _frames = 0;
  DateTime? _lastFrame;
  Timer? _ticker;

  DemoSource? _demo;
  final poseSource = ValueNotifier<String>('');
  final rosMessages = ValueNotifier<List<String>>(const []);
  DateTime? _lastAmcl;
  Timer? _mapWatch;
  final demo = ValueNotifier<bool>(false);

  String _url = Config.defaultUrl;
  String get url => _url;
  bool _wantConnected = false;
  Timer? _retry;

  RosController() {
    _ros.onClosed = _onClosed;
    _ros.onStatus = (level, msg) {
      final l = ['[$level] $msg', ...rosMessages.value];
      rosMessages.value = l.length > 30 ? l.sublist(0, 30) : l;
    };
    _registerTopics();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      fps.value = _frames;
      _frames = 0;
      final last = _lastFrame;
      live.value =
          last != null && DateTime.now().difference(last).inMilliseconds < 2000;
      tick.value = DateTime.now();
    });
  }

  // ---------------------------------------------------------------- link

  Future<void> connect(String url) async {
    if (_demo != null) stopDemo();
    _url = url.trim();
    _wantConnected = true;
    _retry?.cancel();
    status.value = LinkStatus.connecting;
    statusMessage.value = 'Connecting to $_url';
    try {
      await _ros.connect(_url);
      status.value = LinkStatus.connected;
      statusMessage.value = 'Connected to $_url';
      // /map is published once. If it never arrives (QoS mismatch), ask the
      // map server for it directly.
      _mapWatch?.cancel();
      _mapWatch = Timer(const Duration(seconds: 3), () {
        if (status.value == LinkStatus.connected &&
            map.value == null &&
            _demo == null) {
          loadMapFromService();
        }
      });
    } catch (_) {
      status.value = LinkStatus.disconnected;
      statusMessage.value =
          'Cannot reach rosbridge at $_url. Check that it is running on port 9090.';
      _scheduleRetry();
    }
  }

  Future<void> disconnect() async {
    if (_demo != null) {
      stopDemo();
      return;
    }
    _wantConnected = false;
    _retry?.cancel();
    await _ros.disconnect();
    status.value = LinkStatus.disconnected;
    statusMessage.value = 'Not connected';
  }

  void _onClosed() {
    status.value = LinkStatus.disconnected;
    statusMessage.value = 'Connection lost. Retrying…';
    _scheduleRetry();
  }

  void _scheduleRetry() {
    if (!_wantConnected) return;
    _retry?.cancel();
    _retry = Timer(const Duration(seconds: 3), () {
      if (_wantConnected) connect(_url);
    });
  }

  // ------------------------------------------------------ subscriptions

  void _registerTopics() {
    _ros.advertise(Topics.goalPose, MsgTypes.poseStamped);
    _ros.advertise(Topics.cmdVel, MsgTypes.twistStamped);
    _ros.advertise(Topics.initialPose, MsgTypes.poseWithCovStamped);

    _subscribeCamera(cameraSource.value);
    _ros.subscribe(Topics.personActivity, MsgTypes.string, _onActivity);
    _ros.subscribe(Topics.map, MsgTypes.occupancyGrid, _onMap);
    _ros.subscribe(Topics.amclPose, MsgTypes.poseWithCovStamped, _onPose);
    // Fallback when AMCL is not running: robot position from odometry.
    _ros.subscribe(Topics.odom, MsgTypes.odometry, _onOdom, throttleMs: 100);
    _ros.subscribe(
      Topics.plan,
      MsgTypes.path,
      (m) => plan.value = _parsePath(m),
    );
    _ros.subscribe(
      Topics.smoothPath,
      MsgTypes.path,
      (m) => smoothPath.value = _parsePath(m),
    );
  }

  void _onCamera(Map<String, dynamic> msg) {
    final data = msg['data'];
    if (data is String) {
      try {
        frame.value = base64Decode(data);
        _frames++;
        _lastFrame = DateTime.now();
      } catch (_) {}
    }
  }

  DateTime? _lastAnnotated;

  /// Annotated (YOLO) frame: always shown while it keeps arriving.
  void _onAnnotatedFrame(Map<String, dynamic> msg) {
    _lastAnnotated = DateTime.now();
    _onCamera(msg);
  }

  /// Raw frame: shown only when no annotated frame arrived recently.
  void _onRawFrame(Map<String, dynamic> msg) {
    final last = _lastAnnotated;
    if (last != null && DateTime.now().difference(last).inSeconds < 3) return;
    _onCamera(msg);
  }

  void _onActivity(Map<String, dynamic> msg) {
    final label = (msg['data'] as String? ?? '').trim();
    if (label.isEmpty || label == activity.value) return;
    activity.value = label;
    final list = [ActivityEntry(label, DateTime.now()), ...history.value];
    history.value = list.length > 40 ? list.sublist(0, 40) : list;
  }

  void _onPose(Map<String, dynamic> msg) {
    final p = msg['pose']?['pose'];
    if (p == null) return;
    final pos = p['position'];
    final q = p['orientation'];
    _lastAmcl = DateTime.now();
    poseSource.value = 'AMCL';
    pose.value = RobotPose(
      (pos['x'] as num).toDouble(),
      (pos['y'] as num).toDouble(),
      _yawFromQuat(q),
    );
  }

  void _onOdom(Map<String, dynamic> msg) {
    final last = _lastAmcl;
    if (last != null && DateTime.now().difference(last).inSeconds < 3) return;
    final p = msg['pose']?['pose'];
    if (p == null) return;
    final pos = p['position'];
    final q = p['orientation'];
    poseSource.value = 'odometry';
    pose.value = RobotPose(
      (pos['x'] as num).toDouble(),
      (pos['y'] as num).toDouble(),
      _yawFromQuat(q),
    );
  }

  List<ui.Offset> _parsePath(Map<String, dynamic> msg) {
    final poses = msg['poses'] as List? ?? const [];
    return [
      for (final p in poses)
        ui.Offset(
          (p['pose']['position']['x'] as num).toDouble(),
          (p['pose']['position']['y'] as num).toDouble(),
        ),
    ];
  }

  Future<void> _onMap(Map<String, dynamic> msg) async {
    final info = msg['info'];
    final w = (info['width'] as num).toInt();
    final h = (info['height'] as num).toInt();
    final rawData = msg['data'];
    final List<int> data;
    if (rawData is String) {
      // Some rosbridge setups send int8[] as base64.
      data = [for (final b in base64Decode(rawData)) b > 127 ? b - 256 : b];
    } else {
      data = [for (final v in rawData as List) (v as num).toInt()];
    }
    if (w == 0 || h == 0 || data.length < w * h) return;

    final pixels = Uint8List(w * h * 4);
    for (var row = 0; row < h; row++) {
      final src = (h - 1 - row) * w; // map row 0 is the bottom; flip for screen
      for (var col = 0; col < w; col++) {
        final v = (data[src + col] as num).toInt();
        final i = (row * w + col) * 4;
        if (v < 0) {
          pixels[i] = 205;
          pixels[i + 1] = 210;
          pixels[i + 2] = 216;
        } else {
          final g = (250 - v * 2.2).round().clamp(20, 250);
          pixels[i] = g;
          pixels[i + 1] = g;
          pixels[i + 2] = g;
        }
        pixels[i + 3] = 255;
      }
    }

    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(pixels, w, h, ui.PixelFormat.rgba8888,
        completer.complete);
    final image = await completer.future;

    final old = map.value;
    map.value = MapData(
      image: image,
      width: w,
      height: h,
      resolution: (info['resolution'] as num).toDouble(),
      originX: (info['origin']['position']['x'] as num).toDouble(),
      originY: (info['origin']['position']['y'] as num).toDouble(),
    );
    old?.image.dispose();
  }

  double _yawFromQuat(Map q) {
    final x = (q['x'] as num).toDouble();
    final y = (q['y'] as num).toDouble();
    final z = (q['z'] as num).toDouble();
    final w = (q['w'] as num).toDouble();
    return math.atan2(2 * (w * z + x * y), 1 - 2 * (y * y + z * z));
  }
  List<String> _topicsFor(CameraSource s) => s == CameraSource.robot
      ? [Topics.cameraRobot]
      : [Topics.cameraAnnotated, Topics.cameraRaw];

  void _subscribeCamera(CameraSource s) {
    for (final t in _topicsFor(s)) {
      _ros.subscribe(
        t,
        MsgTypes.compressedImage,
        t == Topics.cameraAnnotated
            ? _onAnnotatedFrame
            : t == Topics.cameraRobot
                ? _onCamera
                : _onRawFrame,
        throttleMs: 80,
      );
    }
  }

  /// Switch between the surveillance camera (YOLO boxes when the node runs,
  /// raw video otherwise) and the robot's onboard camera.
  void setCameraSource(CameraSource s) {
    if (s == cameraSource.value) return;
    for (final t in _topicsFor(cameraSource.value)) {
      _ros.unsubscribe(t);
    }
    frame.value = null;
    live.value = false;
    _lastFrame = null;
    _lastAnnotated = null;
    cameraSource.value = s;
    _subscribeCamera(s);
  }
  // ---------------------------------------------------------- diagnostics

  Map<String, TopicStat> get topicStats => _ros.stats;

  /// Nodes publishing / subscribing a topic, via rosapi. Null = unknown.
  Future<List<String>?> publishersOf(String topic) =>
      _nodesOf('/rosapi/publishers', 'publishers', topic);
  Future<List<String>?> subscribersOf(String topic) =>
      _nodesOf('/rosapi/subscribers', 'subscribers', topic);

  Future<List<String>?> _nodesOf(
      String service, String key, String topic) async {
    final r = await _ros.callService(service, null,
        args: {'topic': topic}, timeout: const Duration(seconds: 3));
    final v = r?[key];
    if (v is List) return [for (final n in v) '$n'];
    return null;
  }

  // ----------------------------------------------------------------- map

  /// Asks nav2's map_server for the map (service /map_server/map).
  Future<bool> loadMapFromService() async {
    final r = await _ros.callService('/map_server/map', 'nav_msgs/srv/GetMap');
    final m = r?['map'];
    if (m is Map<String, dynamic>) {
      await _onMap(m);
      return true;
    }
    return false;
  }

  /// Reload button: true if a map is now available.
  Future<bool> reloadMap() async {
    if (_demo != null) return true;
    if (status.value != LinkStatus.connected) return false;
    return loadMapFromService();
  }

  /// Tells AMCL where the robot is (publishes /initialpose).
  void sendInitialPose(double x, double y, double yaw) {
    if (_demo != null) {
      _demo!.setPose(x, y, yaw);
      return;
    }
    final cov = List<double>.filled(36, 0.0);
    cov[0] = 0.25;
    cov[7] = 0.25;
    cov[35] = 0.0685;
    _ros.publish(Topics.initialPose, {
      'header': {
        'stamp': {'sec': 0, 'nanosec': 0},
        'frame_id': 'map',
      },
      'pose': {
        'pose': {
          'position': {'x': x, 'y': y, 'z': 0.0},
          'orientation': {
            'x': 0.0,
            'y': 0.0,
            'z': math.sin(yaw / 2),
            'w': math.cos(yaw / 2),
          },
        },
        'covariance': cov,
      },
    });
  }

  // ---------------------------------------------------------- demo mode

  /// Simulated data so the UI can be developed without ROS.
  void startDemo() {
    if (_demo != null) return;
    _wantConnected = false;
    _retry?.cancel();
    _ros.disconnect();
    _demo = DemoSource(this)..start();
    demo.value = true;
    status.value = LinkStatus.connected;
    statusMessage.value = 'Demo mode: simulated data, no ROS needed';
  }

  void stopDemo() {
    _demo?.stop();
    _demo = null;
    demo.value = false;
    status.value = LinkStatus.disconnected;
    statusMessage.value = 'Not connected';
    frame.value = null;
    map.value = null;
    pose.value = null;
    plan.value = const [];
    smoothPath.value = const [];
    goal.value = null;
    activity.value = null;
    history.value = const [];
    live.value = false;
    fps.value = 0;
  }

  // Used by the demo source to push data in.
  void feedFrame(Uint8List bytes) {
    frame.value = bytes;
    _frames++;
    _lastFrame = DateTime.now();
  }

  void feedActivity(String label) => _onActivity({'data': label});

  void feedMap(Map<String, dynamic> msg) {
    _onMap(msg);
  }

  // ------------------------------------------------------------ commands

  /// Publishes a navigation goal on /goal_pose (frame: map).
  void sendGoal(double x, double y, double yaw) {
    goal.value = GoalPose(x, y, yaw);
    if (_demo != null) {
      _demo!.setGoal(x, y);
      return;
    }
    _ros.publish(Topics.goalPose, {
      'header': {
        'stamp': {'sec': 0, 'nanosec': 0},
        'frame_id': 'map',
      },
      'pose': {
        'position': {'x': x, 'y': y, 'z': 0.0},
        'orientation': {
          'x': 0.0,
          'y': 0.0,
          'z': math.sin(yaw / 2),
          'w': math.cos(yaw / 2),
        },
      },
    });
  }

  /// Publishes /cmd_vel as geometry_msgs/TwistStamped (Jazzy setup).
  void sendVelocity(double linear, double angular) {
    if (_demo != null) {
      _demo!.setVelocity(linear, angular);
      return;
    }
    _ros.publish(Topics.cmdVel, {
      'header': {
        'stamp': {'sec': 0, 'nanosec': 0},
        'frame_id': 'base_link',
      },
      'twist': {
        'linear': {'x': linear, 'y': 0.0, 'z': 0.0},
        'angular': {'x': 0.0, 'y': 0.0, 'z': angular},
      },
    });
  }

  void stopRobot() => sendVelocity(0, 0);

  void dispose() {
    _wantConnected = false;
    _retry?.cancel();
    _ticker?.cancel();
    _mapWatch?.cancel();
    _demo?.stop();
    _ros.disconnect();
    for (final n in [
      status,
      statusMessage,
      frame,
      activity,
      history,
      map,
      pose,
      plan,
      smoothPath,
      goal,
      cameraSource,
      fps,
      live,
      tick,
      demo,
      poseSource,
      rosMessages,
    ]) {
      n.dispose();
    }
  }
}
