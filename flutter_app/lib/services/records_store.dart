import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../models/models.dart';
import 'ros_controller.dart';

/// People/activity records, grouped by category in the UI.
/// Detections from /person_activity are added automatically; you can also
/// add people by hand. Records are saved to
/// %APPDATA%\surveillance_console\records.json (demo records are not saved).
class RecordsStore {
  final RosController ros;
  final records = ValueNotifier<List<ActivityRecord>>(const []);
  int _nextId = 1;
  bool _disposed = false;

  RecordsStore(this.ros) {
    ros.activity.addListener(_onActivity);
    _load();
  }

  File? get _file {
    final base = Platform.environment['APPDATA'];
    if (base == null) return null;
    final s = Platform.pathSeparator;
    return File('$base${s}surveillance_console${s}records.json');
  }

  void _onActivity() {
    final a = ros.activity.value;
    if (a == null) return;
    final cat = categoryOf(a);
    if (cat == null) return;
    _add(ActivityRecord(
      id: _nextId++,
      person: 'Detected person',
      category: cat,
      time: DateTime.now(),
      manual: false,
      demo: ros.demo.value,
      note: '',
    ));
  }

  void addManual(String person, String category, String note) {
    _add(ActivityRecord(
      id: _nextId++,
      person: person,
      category: category,
      time: DateTime.now(),
      manual: true,
      demo: false,
      note: note,
    ));
  }

  void remove(int id) {
    records.value = records.value.where((r) => r.id != id).toList();
    _save();
  }

  void clear() {
    records.value = const [];
    _save();
  }

  void _add(ActivityRecord r) {
    final l = [r, ...records.value];
    records.value = l.length > 1000 ? l.sublist(0, 1000) : l;
    _save();
  }

  Future<void> _load() async {
    try {
      final f = _file;
      if (f == null || !await f.exists()) return;
      final list = jsonDecode(await f.readAsString()) as List;
      final loaded = [
        for (final e in list) ActivityRecord.fromJson(e as Map<String, dynamic>)
      ];
      if (_disposed) return;
      final merged = [...records.value, ...loaded]
        ..sort((a, b) => b.time.compareTo(a.time));
      records.value = merged;
      final maxId = merged.fold<int>(0, (m, r) => math.max(m, r.id));
      _nextId = math.max(_nextId, maxId + 1);
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final f = _file;
      if (f == null) return;
      await f.parent.create(recursive: true);
      final data =
          records.value.where((r) => !r.demo).map((r) => r.toJson()).toList();
      await f.writeAsString(jsonEncode(data));
    } catch (_) {}
  }

  void dispose() {
    _disposed = true;
    try {
      ros.activity.removeListener(_onActivity);
    } catch (_) {}
    records.dispose();
  }
}
