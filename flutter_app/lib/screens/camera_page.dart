import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../models/models.dart';
import '../services/ros_controller.dart';
import '../widgets/camera_panel.dart';
import '../widgets/panel.dart';

class CameraPage extends StatelessWidget {
  const CameraPage({super.key});

  String _clock(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final ros = context.read<RosController>();
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Expanded(child: CameraPanel()),
          const SizedBox(width: 14),
          SizedBox(
            width: 320,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 220,
                  child: Panel(
                    title: 'Detected now',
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
                        return Container(
                          color: color.withOpacity(0.10),
                          alignment: Alignment.center,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 64,
                                height: 64,
                                decoration: BoxDecoration(
                                  color: color.withOpacity(0.15),
                                  shape: BoxShape.circle,
                                  border: Border.all(color: color, width: 2),
                                ),
                                child: Icon(activityIcon(label),
                                    size: 34, color: color),
                              ),
                              const SizedBox(height: 10),
                              Text(label,
                                  style: TextStyle(
                                      fontSize: 26,
                                      fontWeight: FontWeight.w700,
                                      color: color)),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Expanded(
                  child: Panel(
                    title: 'Recent changes',
                    child: ValueListenableBuilder<List<ActivityEntry>>(
                      valueListenable: ros.history,
                      builder: (_, items, __) {
                        if (items.isEmpty) {
                          return const EmptyState(
                            icon: Icons.history,
                            message: 'Changes in activity will be listed here.',
                          );
                        }
                        return ListView.separated(
                          itemCount: items.length > 15 ? 15 : items.length,
                          separatorBuilder: (_, __) =>
                              const Divider(height: 1, color: AppColors.line),
                          itemBuilder: (_, i) => ListTile(
                            dense: true,
                            visualDensity: VisualDensity.compact,
                            leading: Icon(Icons.circle,
                                size: 10,
                                color: AppColors.forActivity(items[i].label)),
                            title: Text(items[i].label),
                            trailing: Text(_clock(items[i].time),
                                style:
                                    const TextStyle(color: AppColors.muted)),
                          ),
                        );
                      },
                    ),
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
