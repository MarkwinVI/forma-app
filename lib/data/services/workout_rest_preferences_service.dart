import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// The rest between sets the user chose for each exercise, kept on the
/// device. An exercise with no entry rests for [defaultSeconds]; an entry of
/// 0 is the user turning the timer off, and is kept so it stays off.
class WorkoutRestPreferencesService {
  static const _storageKey = 'workout_rest_intervals_v1';

  /// The rest every exercise starts with until the user picks their own.
  static const defaultSeconds = 90;

  /// The rest for [exerciseId] given what [loadRestIntervals] returned.
  static int restFor(Map<String, int> stored, String exerciseId) =>
      stored[exerciseId] ?? defaultSeconds;

  Future<Map<String, int>> loadRestIntervals() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return {};

    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) return {};

    return {
      for (final entry in decoded.entries)
        if (entry.value is num && (entry.value as num).toInt() >= 0)
          entry.key: (entry.value as num).toInt(),
    };
  }

  Future<void> saveRestInterval(String exerciseId, int seconds) async {
    final prefs = await SharedPreferences.getInstance();
    final current = await loadRestIntervals();
    current[exerciseId] = seconds < 0 ? 0 : seconds;
    await prefs.setString(_storageKey, jsonEncode(current));
  }
}
