import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/config.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../services/ros_controller.dart';
import 'panel.dart';

class ActivityPanel extends StatelessWidget {
  const ActivityPanel({super.key});

  String _clock(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

  IconData _icon(String label) {
    switch (label.toLowerCase()) {
      case 'running':
        return Icons.directions_run;
      case 'walking':
        return Icons.directions_walk;
      default:
        return Icons.accessibility_new;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ros = context.read<RosController>();
    return Panel(
      title: 'Person activity',
      trailing: const Text(
        Topics.personActivity,
        style: TextStyle(fontSize: 12, color: AppColors.muted),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 220,
            child: ValueListenableBuilder<String?>(
              valueListenable: ros.activity,
              builder: (_, label, __) {
                if (label == null) {
                  return const EmptyState(
                    icon: Icons.person_search_outlined,
                    message: 'Waiting for activity data.',
                  );
                }
                final color = AppColors.forActivity(label);
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  color: color.withOpacity(0.10),
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: color.withOpacity(0.15),
                          shape: BoxShape.circle,
                          border: Border.all(color: color, width: 2),
                        ),
                        child: Icon(_icon(label), size: 30, color: color),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          color: color,
                        ),
                      ),
                      const Text(
                        'Detected now',
                        style: TextStyle(fontSize: 12, color: AppColors.muted),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          const VerticalDivider(width: 1, color: AppColors.line),
          Expanded(
            child: ValueListenableBuilder<List<ActivityEntry>>(
              valueListenable: ros.history,
              builder: (_, items, __) {
                int count(String l) =>
                    items.where((e) => e.label.toLowerCase() == l).length;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                      child: Row(
                        children: [
                          for (final l in const ['Walking', 'Staying', 'Running'])
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: _CountChip(
                                label: l,
                                count: count(l.toLowerCase()),
                                color: AppColors.forActivity(l),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const Divider(height: 1, color: AppColors.line),
                    Expanded(
                      child: items.isEmpty
                          ? const EmptyState(
                              icon: Icons.history,
                              message: 'Changes in activity will be listed here.',
                            )
                          : ListView.separated(
                              itemCount: items.length,
                              separatorBuilder: (_, __) => const Divider(
                                  height: 1, color: AppColors.line),
                              itemBuilder: (_, i) {
                                final e = items[i];
                                return ListTile(
                                  dense: true,
                                  visualDensity: VisualDensity.compact,
                                  leading: Icon(Icons.circle,
                                      size: 10,
                                      color: AppColors.forActivity(e.label)),
                                  title: Text(e.label),
                                  trailing: Text(_clock(e.time),
                                      style: const TextStyle(
                                          color: AppColors.muted)),
                                );
                              },
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _CountChip extends StatelessWidget {
  final String label;
  final int count;
  final Color color;
  const _CountChip(
      {required this.label, required this.count, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        '$label  $count',
        style: TextStyle(
            color: color, fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }
}
