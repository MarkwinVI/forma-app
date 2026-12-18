import 'package:shared_preferences/shared_preferences.dart';

/// The two tips a new program's first open of the Train tab explains itself
/// with, in the order they come.
enum TrainTip {
  /// Why these exercises.
  why,

  /// How to change them.
  edit,
}

/// Which Train tip an account is on, kept on the device. Setup starts them;
/// an account that never ran setup here has none, so an update does not
/// explain the tab to people who already train from it.
class TrainTipsService {
  static String _key(String userId) => 'train_tip_v1_$userId';

  /// A new program was built: the tips start from the first one.
  Future<void> begin(String userId) => _write(userId, TrainTip.why);

  /// The tip to show, or null when there is none left.
  Future<TrainTip?> current(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    return TrainTip.values.asNameMap()[prefs.getString(_key(userId))];
  }

  /// [tip] has been read: on to the one after it, which is returned.
  Future<TrainTip?> advance(String userId, TrainTip tip) async {
    final next = after(tip);
    if (next == null) {
      await finish(userId);
    } else {
      await _write(userId, next);
    }
    return next;
  }

  /// The tips are over, read or not.
  Future<void> finish(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key(userId));
  }

  static TrainTip? after(TrainTip tip) =>
      tip == TrainTip.why ? TrainTip.edit : null;

  Future<void> _write(String userId, TrainTip tip) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key(userId), tip.name);
  }
}
