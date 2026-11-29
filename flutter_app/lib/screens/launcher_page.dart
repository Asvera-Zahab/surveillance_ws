import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../services/launcher_controller.dart';
import '../services/ros_controller.dart';
import '../widgets/panel.dart';

/// Start and stop every ROS process from here. No Ubuntu or PowerShell needed.
class LauncherPage extends StatelessWidget {
  const LauncherPage({super.key});

  Color _dot(ProcState s) {
    switch (s) {
      case ProcState.running:
        return AppColors.teal;
      case ProcState.starting:
        return AppColors.amber;
      case ProcState.stopped:
        return AppColors.line;
    }
  }

  Widget _card(LauncherController lc, ProcDef d) {
    return ValueListenableBuilder<ProcState>(
      valueListenable: lc.states[d.key]!,
      builder: (_, st, __) => ValueListenableBuilder<String>(
        valueListenable: lc.selected,
        builder: (_, sel, __) {
          final busy = st != ProcState.stopped;
          return InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => lc.selected.value = d.key,
            child: Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: sel == d.key ? AppColors.teal : AppColors.line,
                  width: sel == d.key ? 2 : 1,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration:
                        BoxDecoration(color: _dot(st), shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(d.title,
                            style: const TextStyle(
                                fontWeight: FontWeight.w600, fontSize: 14)),
                        const SizedBox(height: 2),
                        Text(d.subtitle,
                            style: const TextStyle(
                                color: AppColors.muted, fontSize: 12)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  busy
                      ? OutlinedButton(
                          onPressed: () => lc.stop(d.key),
                          child: const Text('Stop'))
                      : FilledButton(
                          onPressed: () => lc.start(d.key),
                          child: const Text('Start')),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lc = context.read<LauncherController>();
    final ros = context.read<RosController>();
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              FilledButton.icon(
                onPressed: lc.startAll,
                icon: const Icon(Icons.play_arrow),
                label: const Text('Start all and connect'),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: lc.stopAll,
                icon: const Icon(Icons.stop),
                label: const Text('Stop all'),
              ),
              const Spacer(),
              ValueListenableBuilder<bool>(
                valueListenable: lc.softwareRendering,
                builder: (_, v, __) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Switch(
                        value: v,
                        onChanged: (x) => lc.softwareRendering.value = x),
                    const Text('Software rendering'),
                    const SizedBox(width: 16),
                  ],
                ),
              ),
              SizedBox(
                width: 220,
                child: TextFormField(
                  initialValue: lc.distro.value,
                  decoration: const InputDecoration(
                      labelText: 'WSL distro name',
                      helperText: 'Check with: wsl -l -v'),
                  onChanged: (v) => lc.distro.value = v,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ValueListenableBuilder<bool>(
            valueListenable: ros.demo,
            builder: (_, demo, __) => demo
                ? Container(
                    padding: const EdgeInsets.all(10),
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: AppColors.amber.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      'Demo mode is on: processes here are simulated. Stop the demo to start real ones.',
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 400,
                  child: ListView(
                    children: [for (final d in LauncherController.defs) _card(lc, d)],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: ValueListenableBuilder<String>(
                    valueListenable: lc.selected,
                    builder: (_, key, __) {
                      final def = LauncherController.defs
                          .firstWhere((d) => d.key == key);
                      return Panel(
                        title: 'Log: ${def.title}',
                        trailing: TextButton(
                          onPressed: () => lc.clearLog(key),
                          child: const Text('Clear'),
                        ),
                        child: Container(
                          color: const Color(0xFF16222E),
                          child: ValueListenableBuilder<int>(
                            valueListenable: lc.logTick,
                            builder: (_, __, ___) {
                              final lines = lc.logs[key]!;
                              if (lines.isEmpty) {
                                return const Center(
                                  child: Text(
                                    'No output yet. Press Start.',
                                    style: TextStyle(color: Colors.white54),
                                  ),
                                );
                              }
                              return SelectionArea(
                                child: ListView.builder(
                                  reverse: true, // newest line stays in view
                                  padding: const EdgeInsets.all(12),
                                  itemCount: lines.length,
                                  itemBuilder: (_, i) => Text(
                                    lines[lines.length - 1 - i],
                                    style: const TextStyle(
                                      fontFamily: 'Consolas',
                                      fontSize: 12.5,
                                      height: 1.35,
                                      color: Color(0xFFD6DEE6),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
