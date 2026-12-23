import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'ros_controller.dart';

enum ProcState { stopped, starting, running }

class ProcDef {
  final String key;
  final String title;
  final String subtitle;
  final String command;
  final List<String> kill; // pkill -f patterns ([x] trick avoids self-match)
  const ProcDef({
    required this.key,
    required this.title,
    required this.subtitle,
    required this.command,
    required this.kill,
  });
}

/// Starts and stops the ROS processes inside WSL2 from the app, so nobody
/// has to open Ubuntu or PowerShell. On a laptop without ROS (or in demo
/// mode) the processes are simulated.
class LauncherController {
  final RosController ros;

  /// Name shown by `wsl -l -v` in PowerShell.
  final distro = ValueNotifier<String>('Ubuntu-24.04');
  final selected = ValueNotifier<String>('gazebo');
  /// Turn on if the Gazebo window crashes or renders badly under WSL.
  final softwareRendering = ValueNotifier<bool>(false);
  final logTick = ValueNotifier<int>(0);

  static const defs = [
    ProcDef(
      key: 'gazebo',
      title: 'Gazebo world',
      subtitle: 'Custom room, TurtleBot3 and camera bridge',
      command: 'ros2 launch surveillance_bringup surveillance_world.launch.py',
      kill: [
        'surveillance_worl[d]',
        'gz si[m]',
        'parameter_brid[g]e',
        'robot_state_publishe[r]',
      ],
    ),
    ProcDef(
      key: 'map_view',
      title: 'Map server',
      subtitle: 'Simple option: map + odometry. Not together with AMCL',
      command: 'ros2 launch surveillance_bringup map_view.launch.py',
      kill: [
        'map_serve[r]',
        'lifecycle_manage[r]',
        'static_transform_publishe[r]',
      ],
    ),
    ProcDef(
      key: 'rosbridge',
      title: 'rosbridge',
      subtitle: 'WebSocket gateway for this app (port 9090)',
      command: 'ros2 launch rosbridge_server rosbridge_websocket_launch.xml',
      kill: ['rosbridge_websocke[t]', 'rosapi_nod[e]'],
    ),
    ProcDef(
      key: 'cam_compress',
      title: 'Camera compression',
      subtitle: 'Raw camera to JPEG for the Raw camera view',
      command:
          'ros2 run image_transport republish raw compressed --ros-args -r in:=/surveillance_camera/image_raw -r out/compressed:=/surveillance_camera/image_raw/compressed',
      kill: ['republis[h]'],
    ),
    ProcDef(
      key: 'yolo',
      title: 'YOLO perception',
      subtitle: "Ayesha's YOLO node plus person_responder (suspicious person -> goal)",
      command: 'ros2 launch vision_perception vision.launch.py',
      kill: [
        'vision.launc[h]',
        'yolo_nod[e]',
        'person_responde[r]',
      ],
    ),
    ProcDef(
      key: 'localization',
      title: 'Localization (AMCL)',
      subtitle: 'Replaces Map server (has its own). Then Set initial pose',
      command:
          'ros2 launch nav2_bringup localization_launch.py map:=\$HOME/surveillance_ws/src/surveillance_bringup/maps/surveillance_map.yaml use_sim_time:=True',
      kill: ['localization_launc[h]', 'nav2_amc[l]', 'nav2_map_serve[r]', 'lifecycle_manage[r]'],
    ),
    ProcDef(
      key: 'custom_nav',
      title: 'Custom navigation',
      subtitle: "Ayela's A*, smoothing and MPC (when her launch file exists)",
      command: 'ros2 launch custom_navigation custom_nav.launch.py',
      kill: ['custom_nav.launc[h]', 'planner_nod[e]', 'controller_nod[e]'],
    ),
  ];

  final Map<String, ValueNotifier<ProcState>> states = {};
  final Map<String, List<String>> logs = {};
  final Map<String, Process> _procs = {};

  LauncherController(this.ros) {
    for (final d in defs) {
      states[d.key] = ValueNotifier(ProcState.stopped);
      logs[d.key] = [];
    }
  }

 bool get _simulated => ros.demo.value || kIsWeb || !Platform.isWindows;

  ProcDef _def(String key) => defs.firstWhere((d) => d.key == key);

  List<String> _wslArgs() {
    final d = distro.value.trim();
    return d.isEmpty ? <String>[] : ['-d', d];
  }

  String _script(String cmd) =>
      'source /opt/ros/jazzy/setup.bash; '
      'if [ -f ~/surveillance_ws/install/setup.bash ]; then source ~/surveillance_ws/install/setup.bash; fi; '
      'export TURTLEBOT3_MODEL=waffle; export ROS_DOMAIN_ID=30; export PYTHONUNBUFFERED=1; '
      '${softwareRendering.value ? 'export LIBGL_ALWAYS_SOFTWARE=1; ' : ''}'
      'exec $cmd';

  static final _ansi = RegExp(r'\x1B\[[0-9;]*[A-Za-z]');

  void _log(String key, String line) {
    final clean = line.replaceAll('\u0000', '').replaceAll(_ansi, '');
    if (clean.trim().isEmpty) return;
    final l = logs[key]!;
    l.add(clean);
    if (l.length > 500) l.removeRange(0, l.length - 500);
    logTick.value++;
  }

  void clearLog(String key) {
    logs[key]!.clear();
    logTick.value++;
  }

  Future<void> start(String key) async {
    final st = states[key]!;
    if (st.value != ProcState.stopped) return;
    final d = _def(key);
    selected.value = key;

    if (_simulated) {
      _log(key, '[simulated] ${d.command}');
      _log(key, '[simulated] ${d.title} is running (no ROS on this machine or demo mode).');
      st.value = ProcState.running;
      return;
    }

    st.value = ProcState.starting;
    _log(key, '> starting ${d.title}');
    try {
      final p = await Process.start(
          'wsl', [..._wslArgs(), 'bash', '-lc', _script(d.command)]);
      _procs[key] = p;
      st.value = ProcState.running;
      const dec = Utf8Decoder(allowMalformed: true);
      p.stdout
          .transform(dec)
          .transform(const LineSplitter())
          .listen((l) => _log(key, l));
      p.stderr
          .transform(dec)
          .transform(const LineSplitter())
          .listen((l) => _log(key, l));
      unawaited(p.exitCode.then((code) {
        _log(key, '> exited with code $code');
        _procs.remove(key);
        st.value = ProcState.stopped;
      }));
    } catch (e) {
      _log(key,
          'Could not start: $e\nIs WSL installed, and is the distro name "${distro.value}" correct? (check with: wsl -l -v)');
      st.value = ProcState.stopped;
    }
  }

  Future<void> stop(String key) async {
    final st = states[key]!;
    final d = _def(key);
    if (_simulated || !_procs.containsKey(key)) {
      _log(key, '> stopped ${d.title}');
      st.value = ProcState.stopped;
      return;
    }
    _log(key, '> stopping ${d.title}');
    try {
      final script =
          '${d.kill.map((p) => "pkill -f '$p'").join('; ')}; true';
      await Process.run('wsl', [..._wslArgs(), 'bash', '-lc', script]);
    } catch (_) {}
    _procs[key]?.kill();
  }

  /// Bring up the complete real stack in dependency order, then connect.
  Future<void> startAll() async {
    const seq = [
      ['gazebo', 20],
      ['localization', 8],
      ['custom_nav', 2],
      ['rosbridge', 4],
      ['cam_compress', 1],
      ['yolo', 2],
    ];
    final sim = _simulated;
    for (final s in seq) {
      await start(s[0] as String);
      if (!sim) await Future.delayed(Duration(seconds: s[1] as int));
    }
    if (!sim) {
      await ros.connect(ros.url);
      // The robot spawns at the world origin; tell AMCL so goals work at once.
      // Sent twice: a message sent before AMCL is active is silently lost.
      for (var i = 0; i < 2; i++) {
        await Future.delayed(const Duration(seconds: 3));
        ros.sendInitialPose(0.0, 0.0, 0.0);
      }
    }
  }

  Future<void> stopAll() async {
    for (final d in defs) {
      if (states[d.key]!.value != ProcState.stopped) await stop(d.key);
    }
  }

  void dispose() {
    for (final p in _procs.values) {
      p.kill();
    }
    for (final s in states.values) {
      s.dispose();
    }
    distro.dispose();
    softwareRendering.dispose();
    selected.dispose();
    logTick.dispose();
  }
}
