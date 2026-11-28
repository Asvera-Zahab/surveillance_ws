import 'dart:ui' as ui;

enum LinkStatus { disconnected, connecting, connected }

enum CameraSource { annotated, raw, robot }

class RobotPose {
  final double x;
  final double y;
  final double yaw;
  const RobotPose(this.x, this.y, this.yaw);
}

class GoalPose {
  final double x;
  final double y;
  final double yaw;
  const GoalPose(this.x, this.y, this.yaw);
}

class MapData {
  final ui.Image image;
  final int width;
  final int height;
  final double resolution;
  final double originX;
  final double originY;
  const MapData({
    required this.image,
    required this.width,
    required this.height,
    required this.resolution,
    required this.originX,
    required this.originY,
  });
}

class ActivityEntry {
  final String label;
  final DateTime time;
  const ActivityEntry(this.label, this.time);
}

const kCategories = ['Walking', 'Staying', 'Running'];

/// Returns Walking / Staying / Running, or null for any other label.
String? categoryOf(String label) {
  final l = label.trim().toLowerCase();
  for (final c in kCategories) {
    if (c.toLowerCase() == l) return c;
  }
  return null;
}

class ActivityRecord {
  final int id;
  final String person;
  final String category;
  final DateTime time;
  final bool manual; // added by hand in the app
  final bool demo; // came from demo mode (never saved)
  final String note;
  const ActivityRecord({
    required this.id,
    required this.person,
    required this.category,
    required this.time,
    required this.manual,
    required this.demo,
    required this.note,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'person': person,
        'category': category,
        'time': time.toIso8601String(),
        'manual': manual,
        'note': note,
      };

  factory ActivityRecord.fromJson(Map<String, dynamic> j) => ActivityRecord(
        id: (j['id'] as num).toInt(),
        person: j['person'] as String? ?? 'Person',
        category: j['category'] as String? ?? 'Walking',
        time: DateTime.tryParse(j['time'] as String? ?? '') ?? DateTime.now(),
        manual: j['manual'] as bool? ?? false,
        demo: false,
        note: j['note'] as String? ?? '',
      );
}
