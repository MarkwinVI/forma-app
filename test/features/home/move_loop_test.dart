import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/features/home/quick_sessions.dart';
import 'package:forma_app/features/home/widgets/move_loop.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// Stands in for the native player: every clip opens at once as an upright
/// 480×854, and the calls made on it are kept in order.
class _FakeVideoPlatform extends VideoPlayerPlatform {
  final calls = <String>[];
  final opened = <String?>[];

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    opened.add(options.dataSource.asset);
    return opened.length;
  }

  // A stream that stays open, as the native player's does.
  @override
  Stream<VideoEvent> videoEventsFor(int playerId) {
    final events = StreamController<VideoEvent>();
    events.add(
      VideoEvent(
        eventType: VideoEventType.initialized,
        duration: const Duration(seconds: 6),
        size: const Size(480, 854),
      ),
    );
    return events.stream;
  }

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async =>
      calls.add('mix $mixWithOthers');

  @override
  Future<void> setLooping(int playerId, bool looping) async =>
      calls.add('loop $looping');

  @override
  Future<void> setVolume(int playerId, double volume) async =>
      calls.add('volume ${volume.toStringAsFixed(0)}');

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}

  @override
  Future<void> play(int playerId) async => calls.add('play');

  @override
  Future<void> pause(int playerId) async => calls.add('pause');

  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;

  @override
  Future<void> dispose(int playerId) async => calls.add('dispose');

  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const SizedBox.expand(key: Key('clip'));
}

void main() {
  const loop = QuickSessionLoop('assets/quick_sessions/loops/childs_pose.mp4');

  Widget box({QuickSessionLoop? loop, bool playing = true}) => MaterialApp(
        home: Center(
          child: SizedBox(
            width: 360,
            height: 240,
            child: MoveLoop(
              loop: loop,
              playing: playing,
              placeholder: const ColoredBox(
                key: Key('photo'),
                color: Colors.black,
              ),
            ),
          ),
        ),
      );

  testWidgets(
      'plays a move’s clip silently, round and round, and holds it '
      'while the session is paused', (tester) async {
    final platform = _FakeVideoPlatform();
    final before = VideoPlayerPlatform.instance;
    VideoPlayerPlatform.instance = platform;
    addTearDown(() => VideoPlayerPlatform.instance = before);

    await tester.pumpWidget(box(loop: loop));
    await tester.pump();
    await tester.pump();

    expect(platform.opened, [loop.asset]);
    expect(find.byKey(const Key('clip')), findsOneWidget);
    expect(platform.calls, containsAll(['mix true', 'volume 0', 'loop true']));
    expect(platform.calls.last, 'play');
    // Cropped to fill the wider box, not letterboxed inside it.
    expect(tester.getSize(find.byType(FittedBox)), const Size(360, 240));

    await tester.pumpWidget(box(loop: loop, playing: false));
    await tester.pump();
    expect(platform.calls.last, 'pause');

    // A move with no clip gives the box back to the photo.
    await tester.pumpWidget(box());
    await tester.pump();
    expect(find.byKey(const Key('clip')), findsNothing);
    expect(find.byKey(const Key('photo')), findsOneWidget);
    // Letting go of the player takes a few turns of the event loop.
    // Letting go of the player waits on its event stream, which closes
    // on the real event loop rather than the test's clock.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    expect(platform.calls, contains('dispose'));
  });

  testWidgets('keeps the photo where no clip can be played', (tester) async {
    await tester.pumpWidget(box(loop: loop));
    await tester.pump();

    expect(find.byKey(const Key('photo')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('every clip a session names is in the bundle', () {
    final loops = [
      for (final session in QuickSessions.all)
        for (final move in session.moves)
          if (move.loop != null) move.loop!.asset,
    ];
    expect(loops, contains(loop.asset));
    for (final asset in loops) {
      expect(File(asset).existsSync(), isTrue, reason: asset);
    }
  });
}
