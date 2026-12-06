import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/polished.dart';
import '../../../core/widgets/type_led.dart';
import 'today_workout_card.dart';
import 'workout_done_burst.dart';

/// The Train tab's day when it has the page to itself — no card around it,
/// nothing under it. One frame for every state: a mono line saying which
/// day this is, the day's content taking whatever room there is, and its
/// one action on the bottom edge.
class TrainDayPage extends StatelessWidget {
  /// "TODAY".
  final String? kicker;

  /// Its quieter partner on the right: "REST DAY".
  final String? kickerRight;

  /// The day itself. It is given the height between the kicker and the
  /// action, and decides what flexes inside it.
  final Widget body;

  /// The action pinned under the body; null for a day with none.
  final Widget? action;

  const TrainDayPage({
    super.key,
    this.kicker,
    this.kickerRight,
    required this.body,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (kicker != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    kicker!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: monoStyle(
                      size: 11,
                      letterSpacing: 1.76,
                      color: AppColors.accentPrimary,
                    ),
                  ),
                ),
                if (kickerRight != null) ...[
                  const SizedBox(width: 10),
                  Text(
                    kickerRight!,
                    style: monoStyle(
                      size: 11,
                      letterSpacing: 1.32,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        Expanded(child: body),
        if (action != null) ...[
          const SizedBox(height: 16),
          action!,
        ],
      ],
    );
  }
}

/// A workout to start, in full: its name, how much is in it, and every
/// exercise as a row that opens the exercise. With the whole list on the
/// page there is nothing left for a "show the workout" button to show.
class TrainDayWorkout extends StatelessWidget {
  final String title;

  /// "6 exercises".
  final String meta;
  final List<TodayWorkoutRow> rows;

  /// Opens a row's exercise. Rows with no exercise behind them stay words.
  final ValueChanged<TodayWorkoutRow>? onRowTap;

  const TrainDayWorkout({
    super.key,
    required this.title,
    required this.meta,
    required this.rows,
    this.onRowTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 44,
            fontWeight: FontWeight.w800,
            color: AppColors.textPrimary,
            letterSpacing: -1.3,
            height: 1.02,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          meta,
          style: const TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w500,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 16),
        const Divider(height: 1, thickness: 1, color: AppColors.divider),
        for (final row in rows) _row(row),
      ],
    );
  }

  Widget _row(TodayWorkoutRow row) {
    final opens = onRowTap != null && row.exerciseId.isNotEmpty;
    final content = Container(
      constraints: const BoxConstraints(minHeight: 46),
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.divider)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    row.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                      height: 1.2,
                    ),
                  ),
                ),
                if (row.tag case final tag?) ...[
                  const SizedBox(width: 8),
                  LevelUpTag(tag: tag),
                ],
              ],
            ),
          ),
          if (opens) ...[
            const SizedBox(width: 8),
            const Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: Color(0xFF66676E),
            ),
          ],
        ],
      ),
    );
    if (!opens) return content;
    return Pressable(onTap: () => onRowTap!(row), child: content);
  }
}

/// A day with nothing left to start, said the way the rest day says its
/// own: a picture in the room there is, a small coloured label, and one
/// centred line under it. The finished workout celebrates; a week that is
/// merely complete wears the still check.
class TrainDayDone extends StatelessWidget {
  /// "WORKOUT FINISHED".
  final String label;

  /// "Done for today".
  final String title;

  /// Whether the picture is the celebration — rings, sparks, a check that
  /// pops in — rather than the still badge.
  final bool celebrate;

  const TrainDayDone({
    super.key,
    required this.label,
    required this.title,
    this.celebrate = true,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Center(
            child: celebrate
                ? const WorkoutDoneBurst()
                : Container(
                    width: 92,
                    height: 92,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.greenSoft,
                      border: Border.all(
                        color: AppColors.green.withValues(alpha: 0.5),
                        width: 1.5,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: const ExcludeSemantics(
                      child: Icon(
                        Icons.check_rounded,
                        size: 44,
                        color: AppColors.green,
                      ),
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontFamily: 'RobotoMono',
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.4,
            color: AppColors.green,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 27,
            fontWeight: FontWeight.w800,
            color: AppColors.textPrimary,
            letterSpacing: -0.54,
          ),
        ),
      ],
    );
  }
}

/// The page's one action, with the squarer corners its sheets use: filled
/// blue for Start, outlined for an action that only looks back.
class TrainDayButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;

  /// Outlined rather than filled: "View workout", or starting a day the
  /// week no longer asks for.
  final bool quiet;

  const TrainDayButton({
    super.key,
    required this.label,
    required this.onTap,
    this.quiet = false,
  });

  static const double radius = 14;

  @override
  Widget build(BuildContext context) {
    if (!quiet) return PillButton(label: label, radius: radius, onTap: onTap);
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
            letterSpacing: -0.2,
          ),
        ),
      ),
    );
  }
}
