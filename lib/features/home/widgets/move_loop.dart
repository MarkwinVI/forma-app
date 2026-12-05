import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../quick_sessions.dart';

/// The picture box of the session player: a move's clip, silent and going
/// round for as long as the move is up, over [placeholder].
///
/// The placeholder is all there is for a move with no clip, and it stays
/// while a clip loads or if it cannot be played, so the box is never empty.
class MoveLoop extends StatefulWidget {
  final QuickSessionLoop? loop;

  /// False holds the clip on its frame, as the session's pause does.
  final bool playing;
  final BorderRadius borderRadius;
  final Widget placeholder;

  /// Set over the picture: the side pill.
  final Widget? child;

  const MoveLoop({
    super.key,
    required this.loop,
    required this.playing,
    required this.placeholder,
    this.borderRadius = BorderRadius.zero,
    this.child,
  });

  @override
  State<MoveLoop> createState() => _MoveLoopState();
}

class _MoveLoopState extends State<MoveLoop> {
  VideoPlayerController? _controller;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(MoveLoop old) {
    super.didUpdateWidget(old);
    if (old.loop?.asset != widget.loop?.asset) {
      _unload();
      _load();
    } else if (old.playing != widget.playing) {
      _applyPlaying();
    }
  }

  @override
  void dispose() {
    _unload();
    super.dispose();
  }

  void _load() {
    final loop = widget.loop;
    if (loop == null) return;
    final controller = VideoPlayerController.asset(
      loop.asset,
      // Whatever the user has playing keeps playing.
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _controller = controller;
    () async {
      try {
        await controller.initialize();
        await controller.setVolume(0);
        await controller.setLooping(true);
      } catch (_) {
        // No player here (tests) or a clip it cannot read: the photo stays.
        return;
      }
      if (!mounted || _controller != controller) return;
      setState(() => _ready = true);
      _applyPlaying();
    }();
  }

  void _unload() {
    _controller?.dispose();
    _controller = null;
    _ready = false;
  }

  void _applyPlaying() {
    final controller = _controller;
    if (controller == null || !_ready) return;
    final change = widget.playing ? controller.play() : controller.pause();
    change.catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return ClipRRect(
      borderRadius: widget.borderRadius,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.placeholder,
          if (controller != null && _ready)
            ExcludeSemantics(
              child: FittedBox(
                fit: BoxFit.cover,
                alignment: Alignment(0, widget.loop?.focusY ?? 0),
                clipBehavior: Clip.hardEdge,
                child: SizedBox(
                  width: controller.value.size.width,
                  height: controller.value.size.height,
                  child: VideoPlayer(controller),
                ),
              ),
            ),
          if (widget.child != null) widget.child!,
        ],
      ),
    );
  }
}
