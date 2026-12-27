import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/polished.dart';
import '../../data/services/sound_cue_service.dart';

/// Full-screen stopwatch for a timed set. Opened from the set's row in the
/// live workout when nothing has been logged for it yet. It opens on a
/// short get-ready count — the time it takes to put the phone down and get
/// into position, a tick on each second — then a start sound marks the
/// moment the hold begins and
/// the big count runs up against the goal on a ring. A second sound marks
/// the goal, so neither moment needs eyes on the screen. Pause exposes ±1s / ±5s fine adjustment for
/// the seconds the stopwatch caught late or ran past. Log hands the seconds
/// back to the workout, which records and ticks the set.
///
/// Returns the logged seconds. Closing counts as logging too, running or
/// paused — the hold is over and the seconds on the clock are what it was
/// — so only closing at zero returns null.
class HoldTimerView extends StatefulWidget {
  final String exerciseName;
  final int setNumber;
  final int totalSets;

  /// The prescribed seconds; the ring fills against it and the count reads
  /// green once it is reached.
  final int goalSeconds;

  /// The get-ready count before the hold starts. Zero starts at once, with
  /// no start sound.
  final Duration getReady;

  static const defaultGetReady = Duration(seconds: 3);

  const HoldTimerView({
    super.key,
    required this.exerciseName,
    required this.setNumber,
    required this.totalSets,
    required this.goalSeconds,
    this.getReady = defaultGetReady,
  });

  @override
  State<HoldTimerView> createState() => _HoldTimerViewState();
}

class _HoldTimerViewState extends State<HoldTimerView>
    with SingleTickerProviderStateMixin {
  /// The hold is measured against the wall clock, not by counting ticks:
  /// a phone that locks mid-hold still comes back with the right seconds.
  /// [_runningSince] is set while holding; [_bankedMs] is what earlier
  /// stretches added up to.
  DateTime? _runningSince;
  int _bankedMs = 0;

  /// When the get-ready count ends and the hold starts; null once it has.
  DateTime? _startsAt;

  /// The last second of the get-ready count that was ticked, so each of
  /// 3, 2 and 1 sounds once.
  int? _tickedCount;

  /// Seconds added or removed with the fine-adjust pills while paused, on
  /// top of what the clock has counted.
  int _adjustmentSeconds = 0;

  /// Redraws every frame while holding, so the ring and count move
  /// smoothly; stopped while paused, when nothing changes on its own.
  late final Ticker _ticker;

  /// Whether the goal haptic has fired; it goes once per hold, the moment
  /// the count first reaches the goal.
  bool _goalAnnounced = false;

  @override
  void initState() {
    super.initState();
    if (widget.getReady > Duration.zero) {
      _startsAt = clock.now().add(widget.getReady);
    } else {
      _runningSince = clock.now();
    }
    _ticker = createTicker(_onTick)..start();
    _keepAwake();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  /// Keeps the screen awake while a hold is running. Only ever enables: the
  /// live workout underneath holds the lock for the whole session and
  /// releases it when it closes, so a hold ending must not switch the
  /// screen off under it. The plugin needs a platform channel, so it is
  /// guarded: in tests (and anywhere it is not registered) a failure is
  /// simply ignored.
  static void _keepAwake() {
    try {
      WakelockPlus.enable().catchError((_) {});
    } catch (_) {
      // Not available on this platform; nothing to do.
    }
  }

  void _onTick(Duration _) {
    final startsAt = _startsAt;
    if (startsAt != null && !clock.now().isBefore(startsAt)) {
      // The hold counts from the moment the count ended, not from the frame
      // that noticed it.
      _startsAt = null;
      _runningSince = startsAt;
      HapticFeedback.mediumImpact();
      SoundCueService.instance.play(SoundCue.holdStart);
    } else if (startsAt != null && _readyCount != _tickedCount) {
      _tickedCount = _readyCount;
      SoundCueService.instance.play(SoundCue.holdTick);
    }
    if (_goalHit && !_goalAnnounced) {
      _goalAnnounced = true;
      HapticFeedback.heavyImpact();
      SoundCueService.instance.play(SoundCue.holdGoal);
    }
    setState(() {});
  }

  bool get _running => _runningSince != null;

  bool get _gettingReady => _startsAt != null;

  /// The get-ready count as it reads: 3, 2, 1.
  int get _readyCount {
    final startsAt = _startsAt;
    if (startsAt == null) return 0;
    final ms = startsAt.difference(clock.now()).inMilliseconds;
    return math.max(1, (ms / 1000).ceil());
  }

  int get _countedMs {
    final since = _runningSince;
    return _bankedMs +
        (since == null ? 0 : clock.now().difference(since).inMilliseconds);
  }

  double get _elapsedSeconds =>
      math.max(0, _countedMs / 1000 + _adjustmentSeconds);

  int get _seconds => _elapsedSeconds.floor();

  bool get _goalHit => widget.goalSeconds > 0 && _seconds >= widget.goalSeconds;

  void _togglePause() {
    // Nothing to pause before the hold has started; the cross is the way
    // out of the count.
    if (_gettingReady) return;
    HapticFeedback.selectionClick();
    setState(() {
      final since = _runningSince;
      if (since != null) {
        _bankedMs += clock.now().difference(since).inMilliseconds;
        _runningSince = null;
        _ticker.stop();
      } else {
        _runningSince = clock.now();
        _ticker.start();
        _keepAwake();
      }
    });
  }

  /// Leaving the timer ends the hold, and what was on the clock is what
  /// gets logged — whether it was still running or already paused. Only a
  /// hold that never got off zero leaves nothing behind.
  void _close() {
    Navigator.of(context).pop(_seconds > 0 ? _seconds : null);
  }

  void _adjust(int delta) {
    HapticFeedback.selectionClick();
    setState(() {
      // Never below zero: an adjustment can take back seconds the stopwatch
      // counted, but not more than it counted.
      final floor = -(_countedMs ~/ 1000);
      _adjustmentSeconds = math.max(floor, _adjustmentSeconds + delta);
      if (_goalHit && !_goalAnnounced) {
        _goalAnnounced = true;
        HapticFeedback.heavyImpact();
      }
    });
  }

  void _log() {
    if (_seconds <= 0) return;
    HapticFeedback.lightImpact();
    Navigator.of(context).pop(_seconds);
  }

  @override
  Widget build(BuildContext context) {
    final seconds = _seconds;
    final goalHit = _goalHit;
    final gettingReady = _gettingReady;
    final ringColor = goalHit ? AppColors.green : AppColors.accentPrimary;
    final progress = widget.goalSeconds <= 0
        ? 0.0
        : math.min(1.0, _elapsedSeconds / widget.goalSeconds);
    final status = gettingReady
        ? 'Get ready…'
        : goalHit
            ? 'Goal reached'
            : _running
                ? 'Holding…'
                : 'Paused';

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        backgroundColor: AppColors.bg,
        // A tap anywhere that is not a control pauses the hold, and another
        // resumes it — hands come off the bar and reach for the phone, and
        // the nearest thing to hit should be the right one. The controls sit
        // above and take their own taps first.
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _togglePause,
          child: SafeArea(
            child: Column(
              children: [
                // Header: what is being held, and the way out.
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 11, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.exerciseName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                                letterSpacing: -0.17,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Set ${widget.setNumber} of ${widget.totalSets}'
                              '${widget.goalSeconds > 0 ? ' · Goal ${widget.goalSeconds}s' : ''}',
                              style: const TextStyle(
                                fontSize: 13,
                                color: AppColors.textSecondary,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Pressable(
                        semanticLabel: 'Close timer',
                        onTap: _close,
                        // Drawn at 34, but the tap catches a 44×44 area.
                        child: Container(
                          width: 44,
                          height: 44,
                          alignment: Alignment.center,
                          child: Container(
                            width: 34,
                            height: 34,
                            decoration: const BoxDecoration(
                              color: AppColors.surface,
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: const Icon(
                              Icons.close_rounded,
                              size: 17,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Ring and count.
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 288,
                        height: 288,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            CustomPaint(
                              painter: _HoldRingPainter(
                                progress: progress,
                                color: ringColor,
                              ),
                            ),
                            Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                // Scaled down only if a count ever outgrows
                                // the ring; four digits fit at full size.
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.baseline,
                                    textBaseline: TextBaseline.alphabetic,
                                    children: [
                                      Text(
                                        gettingReady
                                            ? '$_readyCount'
                                            : '$seconds',
                                        style: const TextStyle(
                                          fontSize: 104,
                                          fontWeight: FontWeight.w800,
                                          color: AppColors.textPrimary,
                                          letterSpacing: -4,
                                          height: 1,
                                          fontFeatures: [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                      // The count-in is a count, not a
                                      // measure: no unit beside it.
                                      if (!gettingReady) ...[
                                        const SizedBox(width: 2),
                                        const Text(
                                          's',
                                          style: TextStyle(
                                            fontSize: 30,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 36),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          status,
                                          maxLines: 2,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 0.27,
                                            color: goalHit
                                                ? AppColors.green
                                                : AppColors.textSecondary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 26),
                      // Fine adjustment, only while paused: the seconds the
                      // stopwatch caught late or ran past.
                      IgnorePointer(
                        ignoring: _running || gettingReady,
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 200),
                          opacity: _running || gettingReady ? 0 : 1,
                          child: SizedBox(
                            height: 40,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                for (final delta in const [-5, -1, 1, 5]) ...[
                                  if (delta != -5) const SizedBox(width: 10),
                                  _AdjustPill(
                                    label:
                                        delta > 0 ? '+${delta}s' : '${delta}s',
                                    onTap: () => _adjust(delta),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Controls: pause/resume, and log.
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 22),
                  child: Row(
                    children: [
                      Pressable(
                        semanticLabel: _running ? 'Pause hold' : 'Resume hold',
                        onTap: gettingReady ? null : _togglePause,
                        child: Container(
                          width: 58,
                          height: 58,
                          decoration: const BoxDecoration(
                            color: AppColors.surface,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            _running || gettingReady
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 26,
                            color: gettingReady
                                ? AppColors.textMuted
                                : AppColors.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Pressable(
                          onTap: seconds > 0 ? _log : null,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            height: 58,
                            decoration: BoxDecoration(
                              color: seconds > 0
                                  ? AppColors.accentPrimary
                                  : AppColors.surface,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            alignment: Alignment.center,
                            child: Opacity(
                              opacity: seconds > 0 ? 1 : 0.5,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.check_rounded,
                                    size: 18,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    seconds > 0
                                        ? 'Log set · ${seconds}s'
                                        : 'Log set',
                                    style: const TextStyle(
                                      fontSize: 16.5,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AdjustPill extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _AdjustPill({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
        decoration: BoxDecoration(
          color: AppColors.surface2,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

/// The goal ring: a faint full track with the elapsed share drawn over it
/// from twelve o'clock, round-capped.
class _HoldRingPainter extends CustomPainter {
  final double progress;
  final Color color;

  const _HoldRingPainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 10.0;
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 20;
    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.07)
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    if (progress > 0) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        2 * math.pi * progress,
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_HoldRingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
