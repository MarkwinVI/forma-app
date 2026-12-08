import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/polished.dart';
import 'today_workout_card.dart';
import 'workout_done_burst.dart';

/// The Train tab's day when it has the page to itself — no card around it,
/// nothing under it. One frame for every state: the day's content taking
/// whatever room there is, and its one action on the bottom edge.
class TrainDayPage extends StatelessWidget {
  /// The day itself. It is given the height above the action, and decides
  /// what flexes inside it.
  final Widget body;

  /// The action pinned under the body; null for a day with none.
  final Widget? action;

  const TrainDayPage({
    super.key,
    required this.body,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
/// exercise as a row saying what today asks of it, which opens the
/// exercise. With the whole list on the page there is nothing left for a
/// "show the workout" button to show.
class TrainDayWorkout extends StatelessWidget {
  final String title;

  /// "Tuesday, 6 exercises".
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
    final tag = row.tag;
    const nameStyle = TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w600,
      color: AppColors.textPrimary,
      letterSpacing: -0.16,
      height: 1.3,
    );
    final content = Container(
      constraints: const BoxConstraints(minHeight: 47),
      padding: const EdgeInsets.symmetric(vertical: 13),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.divider)),
      ),
      // The target sits on the name's first line; a long name wraps under
      // itself rather than losing its last words, and takes its tag along.
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: tag == null
                ? Text(row.name, style: nameStyle)
                : Text.rich(
                    TextSpan(
                      text: row.name,
                      children: [
                        WidgetSpan(
                          alignment: PlaceholderAlignment.middle,
                          child: Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: LevelUpTag(tag: tag, plain: true),
                          ),
                        ),
                      ],
                    ),
                    style: nameStyle,
                  ),
          ),
          if (row.targetLabel.isNotEmpty) ...[
            const SizedBox(width: 12),
            Text(
              row.targetLabel,
              maxLines: 1,
              style: TextStyle(
                fontSize: 15,
                fontWeight: tag == null ? FontWeight.w500 : FontWeight.w600,
                color: tag == null
                    ? AppColors.textSecondary
                    : AppColors.accentPrimary,
                fontFeatures: const [FontFeature.tabularFigures()],
                height: 1.3,
              ),
            ),
          ],
        ],
      ),
    );
    if (!opens) return content;
    return Pressable(onTap: () => onRowTap!(row), child: content);
  }
}

/// The finished day, said the way the rest day says its own: the
/// celebration in the room there is, the title, and one calm line under it.
class TrainDayDone extends StatelessWidget {
  /// "Done for today".
  final String title;

  /// "Pull Day, 6 exercises"; a day with nothing to add goes without.
  final String? line;

  const TrainDayDone({
    super.key,
    required this.title,
    this.line,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Expanded(child: Center(child: WorkoutDoneBurst())),
        const SizedBox(height: 18),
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
        if (line != null) ...[
          const SizedBox(height: 8),
          Text(
            line!,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w500,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ],
    );
  }
}

/// The page's one action, with the squarer corners its sheets use: filled
/// blue for Start, outlined for an action that only looks back.
class TrainDayButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;

  /// Outlined rather than filled: "View workout".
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
