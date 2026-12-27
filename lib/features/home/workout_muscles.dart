import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/polished.dart';
import '../../core/widgets/type_led.dart';
import '../progress/insights_metrics.dart';
import '../progress/widgets/muscle_body_map.dart';

/// The band pinned under a live workout's header: how long the session has
/// run, and the body, front and back, filling in as sets are ticked.
///
/// The time pauses and resumes the session; the figures open Muscles
/// worked; the cross hides the band until the list is back at its top.
class WorkoutStatusStrip extends StatelessWidget {
  final String elapsed;
  final bool isRunning;

  /// Level per muscle group for the sets ticked so far.
  final Map<InsightMuscle, int> levels;
  final bool female;
  final VoidCallback onToggleRunning;
  final VoidCallback onOpenMuscles;
  final VoidCallback onHide;

  const WorkoutStatusStrip({
    super.key,
    required this.elapsed,
    required this.isRunning,
    required this.levels,
    required this.female,
    required this.onToggleRunning,
    required this.onOpenMuscles,
    required this.onHide,
  });

  static const double _figureHeight = 52;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 2, 11, 12),
      child: Row(
        children: [
          Expanded(
            child: Pressable(
              semanticLabel: isRunning ? 'Pause workout' : 'Resume workout',
              semanticValue: elapsed,
              onTap: onToggleRunning,
              child: SizedBox(
                height: _figureHeight,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // With no dot beside the time, the label is what says
                    // the clock has stopped.
                    Text(
                      isRunning ? 'DURATION' : 'PAUSED',
                      style: monoStyle(size: 11, letterSpacing: 1.5),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      elapsed,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        color: isRunning
                            ? AppColors.textPrimary
                            : AppColors.textSecondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Pressable(
            semanticLabel: 'Muscles worked',
            onTap: onOpenMuscles,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final side in BodySide.values) ...[
                  if (side != BodySide.values.first) const SizedBox(width: 4),
                  SizedBox(
                    height: _figureHeight,
                    width: _figureHeight * MuscleBodyMap.aspectRatio,
                    child: MuscleBodyMap(
                      side: side,
                      female: female,
                      levels: levels,
                      background: AppColors.bg,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Pressable(
            semanticLabel: 'Hide duration and muscles',
            onTap: onHide,
            child: Container(
              width: 44,
              height: _figureHeight,
              alignment: Alignment.centerRight,
              child: Container(
                width: 28,
                height: 28,
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.close_rounded,
                  size: 15,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Muscles worked for the workout in progress: the Progress tab's figure
/// and table, counting this session's ticked sets.
Future<void> showWorkoutMusclesSheet(
  BuildContext context, {
  required List<MuscleSets> rows,
  required bool female,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => WorkoutMusclesSheet(rows: rows, female: female),
  );
}

/// Public for its tests.
class WorkoutMusclesSheet extends StatelessWidget {
  final List<MuscleSets> rows;
  final bool female;

  const WorkoutMusclesSheet({
    super.key,
    required this.rows,
    required this.female,
  });

  @override
  Widget build(BuildContext context) {
    final levels = {for (final row in rows) row.muscle: row.level};
    // Filled down the left column first, so the list reads in order.
    final leftCount = (rows.length + 1) ~/ 2;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.9,
      ),
      decoration: const BoxDecoration(
        color: AppColors.bg,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: const Text(
                        'Muscles worked',
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.42,
                          height: 26 / 21,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                  Pressable(
                    semanticLabel: 'Close',
                    onTap: () => Navigator.of(context).pop(),
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: const BoxDecoration(
                        color: AppColors.surface2,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.close_rounded,
                        size: 15,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 20),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: ExcludeSemantics(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _Body(side: BodySide.front, female: female, levels: levels),
                      const SizedBox(width: 12),
                      _Body(side: BodySide.back, female: female, levels: levels),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        for (final row in rows.take(leftCount)) _MuscleRow(row),
                      ],
                    ),
                  ),
                  const SizedBox(width: 22),
                  Expanded(
                    child: Column(
                      children: [
                        for (final row in rows.skip(leftCount)) _MuscleRow(row),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  final BodySide side;
  final bool female;
  final Map<InsightMuscle, int> levels;

  const _Body({
    required this.side,
    required this.female,
    required this.levels,
  });

  @override
  Widget build(BuildContext context) {
    return Flexible(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 132),
            child: AspectRatio(
              aspectRatio: MuscleBodyMap.aspectRatio,
              child: MuscleBodyMap(side: side, female: female, levels: levels),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            side == BodySide.front ? 'FRONT' : 'BACK',
            style: monoStyle(size: 10, letterSpacing: 1.3),
          ),
        ],
      ),
    );
  }
}

class _MuscleRow extends StatelessWidget {
  final MuscleSets row;

  const _MuscleRow(this.row);

  @override
  Widget build(BuildContext context) {
    final color =
        row.sets > 0 ? AppColors.textPrimary : AppColors.textSecondary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: muscleLevelColors[row.level],
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              row.muscle.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, height: 24 / 14, color: color),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            row.exactSetsLabel,
            style: TextStyle(
              fontSize: 14,
              height: 24 / 14,
              fontWeight: FontWeight.w700,
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
