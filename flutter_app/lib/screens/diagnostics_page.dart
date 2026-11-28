import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/config.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../services/ros_controller.dart';
import '../widgets/panel.dart';

class _Check {
  final String topic;
  final String owner; // what has to be running
  final bool input; // true: the app listens. false: the app publishes.
  final bool staleMatters; // continuous stream, so old data is a problem
  const _Check(this.topic, this.owner, this.input, {this.staleMatters = false});
}

const _checks = [
  _Check(Topics.map, 'Map server', true),
  _Check(Topics.amclPose, 'Localization (AMCL)', true),
  _Check(Topics.odom, 'Gazebo world (robot bridge)', true, staleMatters: true),
  _Check(Topics.plan, 'Navigation (Nav2 or Ayela)', true),
  _Check(Topics.smoothPath, 'Navigation (Ayela)', true),
  _Check(Topics.personActivity, 'YOLO perception (Ayesha)', true),
  _Check(Topics.cameraAnnotated, 'YOLO perception (Ayesha)', true,
      staleMatters: true),
  _Check(Topics.cameraRaw, 'Camera compression', true, staleMatters: true),
  _Check(Topics.cmdVel, 'Robot bridge or controller', false),
  _Check(Topics.goalPose, 'Navigation (Nav2 or Ayela)', false),
  _Check(Topics.initialPose, 'Localization (AMCL)', false),
];

enum _Level { ok, warn, bad, unknown }

class _Result {
  final _Level level;
  final String label;
  final String detail;
  const _Result(this.level, this.label, this.detail);
}

/// Asks the real rosbridge (through rosapi) whether each topic has a
/// publisher or listener, and shows how many messages really arrived.
class DiagnosticsPage extends StatefulWidget {
  const DiagnosticsPage({super.key});

  @override
  State<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends State<DiagnosticsPage> {
  late final RosController ros;
  Timer? _timer;
  bool _busy = false;
  DateTime? _lastRun;
  DateTime? _checkedAt;
  final Map<String, List<String>?> _nodes = {};
  final Map<String, int> _prev = {};
  final Map<String, double> _rate = {};

  @override
  void initState() {
    super.initState();
    ros = context.read<RosController>();
    _run();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _run());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  bool _isBridge(String n) => n.contains('rosbridge') || n.contains('rosapi');

  Future<void> _run() async {
    if (_busy || !mounted) return;
    if (ros.status.value != LinkStatus.connected || ros.demo.value) {
      setState(() {});
      return;
    }
    _busy = true;
    final now = DateTime.now();
    final elapsed = _lastRun == null
        ? 3.0
        : now.difference(_lastRun!).inMilliseconds / 1000.0;
    _lastRun = now;
    for (final c in _checks) {
      final n = ros.topicStats[c.topic]?.count ?? 0;
      _rate[c.topic] = elapsed > 0 ? (n - (_prev[c.topic] ?? 0)) / elapsed : 0;
      _prev[c.topic] = n;
    }
    final results = await Future.wait([
      for (final c in _checks)
        c.input ? ros.publishersOf(c.topic) : ros.subscribersOf(c.topic),
    ]);
    if (!mounted) {
      _busy = false;
      return;
    }
    setState(() {
      for (var i = 0; i < _checks.length; i++) {
        _nodes[_checks[i].topic] = results[i];
      }
      _checkedAt = DateTime.now();
      _busy = false;
    });
  }

  _Result _evaluate(_Check c) {
    final nodes = _nodes[c.topic];
    final real = nodes?.where((n) => !_isBridge(n)).toList();
    final stat = ros.topicStats[c.topic];
    final count = stat?.count ?? 0;

    if (c.input) {
      if (count > 0) {
        final age = DateTime.now().difference(stat!.last!).inSeconds;
        final rate = (_rate[c.topic] ?? 0);
        if (c.staleMatters && age > 5) {
          return _Result(_Level.warn, 'Stale', 'last message $age s ago');
        }
        return _Result(_Level.ok, 'OK',
            '$count messages, ${rate.toStringAsFixed(1)} per second, last $age s ago');
      }
      if (nodes == null) {
        return const _Result(_Level.unknown, 'Unknown',
            'rosapi did not answer (is rosbridge fully started?)');
      }
      if (real!.isEmpty) {
        return const _Result(_Level.bad, 'Nobody publishes', 'not started yet');
      }
      return _Result(_Level.warn, 'No message yet',
          'published by ${real.join(', ')}, nothing received');
    }
    if (nodes == null) {
      return const _Result(_Level.unknown, 'Unknown', 'rosapi did not answer');
    }
    if (real!.isEmpty) {
      return const _Result(_Level.bad, 'Nobody listens',
          'the app can send it, but nothing will act on it');
    }
    return _Result(_Level.ok, 'OK', 'listened to by ${real.join(', ')}');
  }

  Color _color(_Level l) {
    switch (l) {
      case _Level.ok:
        return AppColors.teal;
      case _Level.warn:
        return AppColors.amber;
      case _Level.bad:
        return AppColors.red;
      case _Level.unknown:
        return AppColors.muted;
    }
  }

  Widget _row(_Check c) {
    final r = _evaluate(c);
    final color = _color(r.level);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 150,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: color.withOpacity(0.12),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(r.label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: color, fontSize: 12, fontWeight: FontWeight.w600)),
            ),
          ),
          const SizedBox(width: 14),
          SizedBox(
            width: 330,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(c.topic,
                    style: const TextStyle(
                        fontFamily: 'Consolas',
                        fontWeight: FontWeight.w600,
                        fontSize: 13)),
                Text(c.input ? 'App listens' : 'App sends',
                    style:
                        const TextStyle(fontSize: 12, color: AppColors.muted)),
              ],
            ),
          ),
          SizedBox(
            width: 230,
            child: Text(c.owner, style: const TextStyle(fontSize: 13)),
          ),
          Expanded(
            child: Text(r.detail,
                style: const TextStyle(fontSize: 13, color: AppColors.muted)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([ros.status, ros.demo, ros.rosMessages]),
      builder: (_, __) {
        final connected = ros.status.value == LinkStatus.connected;
        final demo = ros.demo.value;
        final live = connected && !demo;
        final results = live ? [for (final c in _checks) _evaluate(c)] : const <_Result>[];
        final okCount = results.where((r) => r.level == _Level.ok).length;

        return Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Text('System check',
                      style:
                          TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                  const SizedBox(width: 12),
                  if (live)
                    Text('$okCount of ${_checks.length} OK',
                        style: TextStyle(
                            color: okCount == _checks.length
                                ? AppColors.teal
                                : AppColors.amber,
                            fontWeight: FontWeight.w600)),
                  if (live && _checkedAt != null) ...[
                    const SizedBox(width: 12),
                    Text(
                        'checked ${DateTime.now().difference(_checkedAt!).inSeconds} s ago',
                        style: const TextStyle(
                            color: AppColors.muted, fontSize: 12)),
                  ],
                  const Spacer(),
                  OutlinedButton.icon(
                    onPressed: live ? _run : null,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Check now'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (demo)
                Container(
                  padding: const EdgeInsets.all(10),
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: AppColors.amber.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                      'Demo mode is on, so there is no real rosbridge to check. Stop the demo and connect to a real one.'),
                ),
              Expanded(
                child: Panel(
                  title: 'Topics',
                  child: !live
                      ? const EmptyState(
                          icon: Icons.fact_check_outlined,
                          message:
                              'Connect to rosbridge to check the real topics.')
                      : ListView.separated(
                          itemCount: _checks.length,
                          separatorBuilder: (_, __) =>
                              const Divider(height: 1, color: AppColors.line),
                          itemBuilder: (_, i) => _row(_checks[i]),
                        ),
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 150,
                child: Panel(
                  title: 'Messages from rosbridge',
                  trailing: const Text('errors such as a wrong message type',
                      style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  child: ValueListenableBuilder<List<String>>(
                    valueListenable: ros.rosMessages,
                    builder: (_, msgs, __) => msgs.isEmpty
                        ? const Padding(
                            padding: EdgeInsets.all(14),
                            child: Text('None. rosbridge has not reported a problem.',
                                style: TextStyle(color: AppColors.muted)),
                          )
                        : SelectionArea(
                            child: ListView.builder(
                              padding: const EdgeInsets.all(10),
                              itemCount: msgs.length,
                              itemBuilder: (_, i) => Text(msgs[i],
                                  style: const TextStyle(
                                      fontFamily: 'Consolas', fontSize: 12)),
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
