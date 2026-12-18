import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/polished.dart';
import '../../../data/services/train_tips_service.dart';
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

  /// Opens the workout's editor, from the pill beside its name.
  final VoidCallback? onEdit;

  /// The tip standing between the name and the list, and what its button
  /// does. Null once both have been read.
  final TrainTip? tip;
  final ValueChanged<TrainTip>? onTipRead;

  const TrainDayWorkout({
    super.key,
    required this.title,
    required this.meta,
    required this.rows,
    this.onRowTap,
    this.onEdit,
    this.tip,
    this.onTipRead,
  });

  @override
  Widget build(BuildContext context) {
    final tip = this.tip;
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 44,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                  letterSpacing: -1.3,
                  height: 1.02,
                ),
              ),
            ),
            if (onEdit != null) _EditPill(onTap: onEdit!),
          ],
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
        AnimatedSize(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: tip == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: TrainTipCard(
                    key: ValueKey(tip),
                    tip: tip,
                    onRead: () => onTipRead?.call(tip),
                  ),
                ),
        ),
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

/// "Edit", drawn like the week's Schedule pill above it.
class _EditPill extends StatelessWidget {
  final VoidCallback onTap;

  const _EditPill({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      semanticLabel: 'Edit workout',
      child: Container(
        // A 44pt touch target around the pill.
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.only(left: 12),
        alignment: Alignment.center,
        child: Container(
          constraints: const BoxConstraints(minHeight: 34),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
          ),
          child: const Text(
            'Edit',
            maxLines: 1,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.15,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

/// One of the two tips a new program explains itself with: the first
/// points down at the exercises, the second up at Edit.
class TrainTipCard extends StatelessWidget {
  final TrainTip tip;
  final VoidCallback onRead;

  const TrainTipCard({super.key, required this.tip, required this.onRead});

  @override
  Widget build(BuildContext context) {
    final why = tip == TrainTip.why;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: why ? 24 : null,
          right: why ? null : 22,
          top: why ? null : -6,
          bottom: why ? -6 : null,
          child: Transform.rotate(
            angle: math.pi / 4,
            child: Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: AppColors.surface2,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 13),
          decoration: BoxDecoration(
            color: AppColors.surface2,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (why) ...[
                      const Text(
                        'Why these exercises?',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                          height: 1.3,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                    ],
                    Text(
                      why
                          ? 'Each exercise was chosen to match your strength, '
                              'available equipment and training goals.'
                          : 'Want something different? Edit lets you add, '
                              'remove or reorder exercises.',
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.4,
                        color: AppColors.textPrimary
                            .withValues(alpha: why ? 0.84 : 1),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Pressable(
                onTap: onRead,
                semanticLabel: why ? 'Next' : 'Got it',
                child: Container(
                  constraints:
                      const BoxConstraints(minWidth: 60, minHeight: 44),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  alignment: Alignment.center,
                  child: Text(
                    why ? 'Next' : 'Got it',
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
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
