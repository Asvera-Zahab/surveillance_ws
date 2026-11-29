import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../models/models.dart';
import '../services/records_store.dart';
import '../widgets/panel.dart';

/// People and activity, sorted into Walking / Staying / Running columns.
class ActivityPage extends StatelessWidget {
  const ActivityPage({super.key});

  String _fmt(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.hour)}:${two(t.minute)}:${two(t.second)}  ${two(t.day)}/${two(t.month)}';
  }

  Future<void> _add(BuildContext context) async {
    final store = context.read<RecordsStore>();
    final nameC = TextEditingController();
    final noteC = TextEditingController();
    var cat = kCategories.first;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Add person'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: nameC,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Name or ID'),
                ),
                const SizedBox(height: 14),
                const Text('Category'),
                const SizedBox(height: 6),
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: [
                    for (final c in kCategories)
                      ButtonSegment(value: c, label: Text(c)),
                  ],
                  selected: {cat},
                  onSelectionChanged: (s) => setS(() => cat = s.first),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: noteC,
                  decoration:
                      const InputDecoration(labelText: 'Note (optional)'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                final n = nameC.text.trim();
                store.addManual(
                    n.isEmpty ? 'Unnamed person' : n, cat, noteC.text.trim());
                Navigator.pop(ctx);
              },
              child: const Text('Add person'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _clear(BuildContext context) async {
    final store = context.read<RecordsStore>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear all records?'),
        content: const Text('This removes every person and activity record.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Clear all')),
        ],
      ),
    );
    if (ok == true) store.clear();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.read<RecordsStore>();
    return Padding(
      padding: const EdgeInsets.all(14),
      child: ValueListenableBuilder<List<ActivityRecord>>(
        valueListenable: store.records,
        builder: (_, all, __) {
          final cols = <Widget>[];
          for (var i = 0; i < kCategories.length; i++) {
            final cat = kCategories[i];
            final color = AppColors.forActivity(cat);
            final items = all.where((r) => r.category == cat).toList();
            if (i > 0) cols.add(const SizedBox(width: 14));
            cols.add(Expanded(
              child: Panel(
                title: '$cat  (${items.length})',
                accent: color,
                trailing: Icon(activityIcon(cat), color: color),
                child: items.isEmpty
                    ? EmptyState(
                        icon: activityIcon(cat),
                        message: 'No one recorded as $cat yet.',
                      )
                    : ListView.separated(
                        itemCount: items.length,
                        separatorBuilder: (_, __) =>
                            const Divider(height: 1, color: AppColors.line),
                        itemBuilder: (_, k) {
                          final r = items[k];
                          return ListTile(
                            dense: true,
                            leading: Icon(
                              r.manual
                                  ? Icons.person_add_alt_1
                                  : Icons.sensors,
                              size: 18,
                              color: AppColors.muted,
                            ),
                            title: Text(r.person),
                            subtitle: Text(
                              '${_fmt(r.time)}${r.manual ? '  Added by you' : '  Detected'}${r.note.isEmpty ? '' : '  -  ${r.note}'}',
                              style: const TextStyle(fontSize: 12),
                            ),
                            trailing: IconButton(
                              tooltip: 'Remove',
                              iconSize: 18,
                              icon: const Icon(Icons.close),
                              onPressed: () => store.remove(r.id),
                            ),
                          );
                        },
                      ),
              ),
            ));
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Text('People and activity',
                      style:
                          TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                  const SizedBox(width: 12),
                  Text('${all.length} records',
                      style: const TextStyle(color: AppColors.muted)),
                  const Spacer(),
                  OutlinedButton.icon(
                    onPressed: all.isEmpty ? null : () => _clear(context),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Clear all'),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: () => _add(context),
                    icon: const Icon(Icons.person_add_alt_1),
                    label: const Text('Add person'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Expanded(child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: cols)),
            ],
          );
        },
      ),
    );
  }
}
