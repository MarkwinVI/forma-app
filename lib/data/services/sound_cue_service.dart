import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The short sounds a hold is run by: one when the get-ready count ends and
/// the hold starts, one when the count reaches the goal.
enum SoundCue {
  holdStart('hold_start'),
  holdGoal('hold_goal');

  /// The sound file's name in the app bundle (iOS, .caf) and in res/raw
  /// (Android, .wav).
  final String assetName;

  const SoundCue(this.assetName);
}

/// Plays a [SoundCue] now, natively, over the `forma/rest_chime` channel
/// the rest chime uses. Played as audio it ignores the ring/silent switch
/// and mixes over music, which is where a hold is usually done.
///
/// Failure-tolerant: when the cue cannot be played natively the system
/// alert sound stands in, so the moment is never silent.
class SoundCueService {
  SoundCueService._();

  static final SoundCueService instance = SoundCueService._();

  static const _channel = MethodChannel('forma/rest_chime');

  Future<void> play(SoundCue cue) async {
    try {
      final played = await _channel.invokeMethod<bool>('playCue', {
        'name': cue.assetName,
      });
      if (played == true) return;
    } catch (error) {
      debugPrint('Sound cue ${cue.assetName} failed: $error');
    }
    try {
      await SystemSound.play(SystemSoundType.alert);
    } catch (_) {
      // Nothing left to fall back on.
    }
  }
}
