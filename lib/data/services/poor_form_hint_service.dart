import 'package:shared_preferences/shared_preferences.dart';

/// Whether the workout screen still owes the user the line that teaches
/// press and hold on a set's tick ("Press and hold the log button to rate
/// your form."). Kept on the device: the line shows in the first few
/// workouts, and stops for good the first time a form is picked that way.
class PoorFormHintService {
  static const _usedKey = 'poor_form_hint_used_v1';
  static const _workoutsKey = 'poor_form_hint_workouts_v1';

  /// Workouts the line appears in before it gives up on being read.
  static const maxWorkouts = 3;

  /// Called once when a workout opens. True when the line should show in
  /// it, which also counts the workout toward [maxWorkouts].
  Future<bool> beginWorkout() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_usedKey) ?? false) return false;
    final shown = prefs.getInt(_workoutsKey) ?? 0;
    if (shown >= maxWorkouts) return false;
    await prefs.setInt(_workoutsKey, shown + 1);
    return true;
  }

  /// A form was picked: the line has done its job.
  Future<void> markUsed() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_usedKey, true);
  }
}
