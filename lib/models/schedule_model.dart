// lib/models/schedule_model.dart
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

/// Canonical day order used across the app.
const List<String> kDaysOfWeek = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// Shared enum for “Quick setup” target (used by the screen).
enum ApplyTarget { selected, weekdays, weekend, all }

/// Per-day configuration for working hours and slot interval.
class DayCfg {
  final bool open;
  /// Minutes since midnight (0..1439)
  final int start;
  /// Minutes since midnight (0..1439)
  final int end;
  /// Minutes between slots (5..180)
  final int interval;

  const DayCfg({
    required this.open,
    required this.start,
    required this.end,
    required this.interval,
  });

  factory DayCfg.open({int start = 9 * 60, int end = 17 * 60, int interval = 60}) =>
      DayCfg(open: true, start: start, end: end, interval: interval);

  factory DayCfg.closed() =>
      const DayCfg(open: false, start: 9 * 60, end: 17 * 60, interval: 60);

  DayCfg copyWith({bool? open, int? start, int? end, int? interval}) => DayCfg(
    open: open ?? this.open,
    start: start ?? this.start,
    end: end ?? this.end,
    interval: (interval ?? this.interval).clamp(5, 180),
  );

  Map<String, dynamic> toMap() => {
    'open': open,
    'start': start,
    'end': end,
    'interval': interval,
  };

  factory DayCfg.fromMap(Map<String, dynamic>? m) {
    if (m == null) return DayCfg.closed();
    final open = (m['open'] as bool?) ?? false;
    final start = (m['start'] as int?) ?? 9 * 60;
    final end = (m['end'] as int?) ?? 17 * 60;
    final interval = ((m['interval'] as int?) ?? 60).clamp(5, 180);
    return DayCfg(open: open, start: start, end: end, interval: interval);
  }
}

/// Versioned schedule stored under therapists/{id}.scheduleV2
class ScheduleV2 {
  final bool accepting;
  final String timezone;
  final Map<String, DayCfg> daySettings;
  final List<DateTimeRange> timeOff;

  ScheduleV2({
    required this.accepting,
    required this.timezone,
    required this.daySettings,
    required this.timeOff,
  });

  /// Default: weekdays 9–17 every 60m, weekend closed.
  static ScheduleV2 initial() {
    final tz = DateTime.now().timeZoneName;
    final map = <String, DayCfg>{};
    for (final d in kDaysOfWeek) {
      map[d] = (d == 'Sat' || d == 'Sun')
          ? DayCfg.closed()
          : DayCfg.open(start: 9 * 60, end: 17 * 60, interval: 60);
    }
    return ScheduleV2(
      accepting: true,
      timezone: tz,
      daySettings: map,
      timeOff: <DateTimeRange>[],
    );
  }

  factory ScheduleV2.fromFirestore(Map<String, dynamic> m) {
    final accepting = (m['accepting'] as bool?) ?? true;
    final timezone = (m['timezone'] as String?) ?? DateTime.now().timeZoneName;

    final ds = <String, DayCfg>{};
    final raw = m['daySettings'];
    if (raw is Map) {
      final mm = raw.cast<String, dynamic>();
      for (final d in kDaysOfWeek) {
        ds[d] = DayCfg.fromMap(mm[d] as Map<String, dynamic>?);
      }
    } else {
      for (final d in kDaysOfWeek) {
        ds[d] = DayCfg.closed();
      }
    }

    final offs = <DateTimeRange>[];
    final to = m['timeOff'];
    if (to is List) {
      for (final x in to) {
        if (x is Map) {
          DateTime? s, e;
          final rs = x['start'];
          final re = x['end'];
          if (rs is Timestamp) s = rs.toDate(); else if (rs is String) s = DateTime.tryParse(rs);
          if (re is Timestamp) e = re.toDate(); else if (re is String) e = DateTime.tryParse(re);
          if (s != null && e != null && !e.isBefore(s)) {
            offs.add(DateTimeRange(start: s, end: e));
          }
        }
      }
    }

    return ScheduleV2(
      accepting: accepting,
      timezone: timezone,
      daySettings: ds,
      timeOff: offs,
    );
  }

  Map<String, dynamic> toFirestore() {
    final dayMap = <String, Map<String, dynamic>>{
      for (final d in kDaysOfWeek) d: (daySettings[d] ?? DayCfg.closed()).toMap(),
    };
    final offs = timeOff
        .map((r) => {
      'start': Timestamp.fromDate(r.start),
      'end': Timestamp.fromDate(r.end),
    })
        .toList();

    return {
      'accepting': accepting,
      'timezone': timezone,
      'daySettings': dayMap,
      'timeOff': offs,
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }
}
