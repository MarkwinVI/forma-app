import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Queues the rest-over chime as audio on iOS, over the `forma/rest_chime`
/// method channel.
///
/// Played as audio the chime ignores the ring/silent switch and mixes over
/// music, where a notification sound is muted. Failure-tolerant throughout:
/// when the chime cannot be queued the caller keeps the notification's own
/// sound, so a workout never notices.
class RestChimeService {
  RestChimeService._();

  static final RestChimeService instance = RestChimeService._();

  static const _channel = MethodChannel('forma/rest_chime');

  bool get _isIOS => !kIsWeb && Platform.isIOS;

  /// Queues the chime for [endsAt], replacing any queued before. Answers
  /// whether it is queued.
  Future<bool> schedule(DateTime endsAt) async {
    if (!_isIOS) return false;
    try {
      return await _channel.invokeMethod<bool>('schedule', {
            'endsAtMs': endsAt.millisecondsSinceEpoch,
          }) ??
          false;
    } catch (error) {
      debugPrint('Rest chime schedule failed: $error');
      return false;
    }
  }

  Future<void> cancel() async {
    if (!_isIOS) return;
    try {
      await _channel.invokeMethod('cancel');
    } catch (error) {
      debugPrint('Rest chime cancel failed: $error');
    }
  }
}
