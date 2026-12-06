import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/polished.dart';
import '../../../core/widgets/type_led.dart';
import '../weekly_quota.dart';

/// The top of the Train tab: whose count this is, the count in a sentence,
/// and the way into the schedule.
///
/// The count is of days trained on the program and says so — a second
/// workout on the same day, or a quick session, does not move it.
class WeekHeader extends StatelessWidget {
  final WeeklyQuota quota;
  final VoidCallback onOpenSchedule;

  const WeekHeader({
    super.key,
    required this.quota,
    required this.onOpenSchedule,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'YOUR PROGRAM',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: monoStyle(
                  size: 11,
                  letterSpacing: 1.65,
                  color: AppColors.textMuted,
                ),
              ),
            ),
            Pressable(
              onTap: onOpenSchedule,
              semanticLabel: 'Open the schedule',
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                padding: const EdgeInsets.only(left: 8),
                alignment: Alignment.center,
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Schedule',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.accentPrimary,
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: AppColors.accentPrimary,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        Semantics(
          label: 'Trained ${quota.done} of ${quota.target} '
              '${quota.target == 1 ? 'day' : 'days'} this week',
          excludeSemantics: true,
          child: Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'Trained '),
                TextSpan(
                  text: '${quota.done}',
                  style: const TextStyle(color: AppColors.green),
                ),
                TextSpan(
                  text: ' of ${quota.target} '
                      '${quota.target == 1 ? 'day' : 'days'} this week',
                ),
              ],
            ),
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
              letterSpacing: -0.5,
              height: 1.15,
            ),
          ),
        ),
      ],
    );
  }
}

/// The card's words when there is nothing to start: today's session is
/// logged, or the week's count is met.
class WeekDoneBody extends StatelessWidget {
  final String title;

  /// A line under the title; a card that has nothing to add goes without.
  final String? line;

  /// Whether the words drop to the bottom of the height given, leaving
  /// the check at the top: for a card taller than these few lines.
  final bool fill;

  const WeekDoneBody({
    super.key,
    required this.title,
    this.line,
    this.fill = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 52,
          height: 52,
          margin: const EdgeInsets.only(top: 2),
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.greenSoft,
          ),
          alignment: Alignment.center,
          child: const ExcludeSemantics(
            child: Icon(Icons.check_rounded, size: 28, color: AppColors.green),
          ),
        ),
        if (fill) const Spacer(),
        const SizedBox(height: 16),
        Text(
          title,
          style: const TextStyle(
            fontSize: 40,
            fontWeight: FontWeight.w800,
            color: AppColors.textPrimary,
            letterSpacing: -1.2,
            height: 1.02,
          ),
        ),
        if (line != null) ...[
          const SizedBox(height: 8),
          Text(
            line!,
            style: const TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w500,
              color: AppColors.textSecondary,
              height: 1.4,
            ),
          ),
        ],
      ],
    );
  }
}

/// Where a day stands in the schedule.
enum WeekSessionState { next, upcoming, rest }

/// One line of the schedule: a workout, or a day off between two.
class WeekSessionRow {
  /// "TODAY", "TOMORROW", "FRIDAY".
  final String label;

  /// The workout's name — "Pull Day" — or "Rest day".
  final String name;
  final WeekSessionState state;

  /// Which workout of its week this is; null for a day off.
  final int? number;

  /// A heading drawn above the row — "NEXT WEEK", on the first day past
  /// Sunday — so the list shows where the week's count starts over.
  final String? heading;

  /// Opens the workout's preview. Null leaves the row as words.
  final VoidCallback? onTap;

  const WeekSessionRow({
    required this.label,
    required this.name,
    required this.state,
    this.number,
    this.heading,
    this.onTap,
  });
}

/// The schedule behind the header's link: the next seven days in order —
/// workouts and the days off between them — with the week's end marked.
Future<void> showScheduleSheet(
  BuildContext context, {
  required List<WeekSessionRow> rows,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.6),
    builder: (sheetContext) {
      final media = MediaQuery.of(sheetContext);

      return Container(
        constraints: BoxConstraints(maxHeight: media.size.height * 0.82),
        padding: EdgeInsets.fromLTRB(20, 10, 20, 18 + media.padding.bottom),
        decoration: const BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 5,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Schedule',
              style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
                letterSpacing: -0.9,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'The next 7 days',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 14),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: rows.length,
                itemBuilder: (context, index) => Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (rows[index].heading case final heading?)
                      Container(
                        padding: const EdgeInsets.only(top: 22, bottom: 10),
                        decoration: const BoxDecoration(
                          border: Border(
                            top: BorderSide(color: AppColors.divider),
                          ),
                        ),
                        child: Text(
                          heading,
                          style: monoStyle(
                            size: 11,
                            letterSpacing: 1.65,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ),
                    _WeekSheetRow(
                      row: rows[index],
                      onTap: rows[index].onTap == null
                          ? null
                          : () {
                              Navigator.of(sheetContext).pop();
                              rows[index].onTap!();
                            },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _WeekSheetRow extends StatelessWidget {
  final WeekSessionRow row;
  final VoidCallback? onTap;

  const _WeekSheetRow({
    required this.row,
    required this.onTap,
  });

  Color get _tone => switch (row.state) {
        WeekSessionState.next => AppColors.accentPrimary,
        WeekSessionState.upcoming ||
        WeekSessionState.rest =>
          AppColors.textMuted,
      };

  @override
  Widget build(BuildContext context) {
    final content = Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.divider)),
      ),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: row.state == WeekSessionState.next
                    ? AppColors.accentPrimary
                    : AppColors.surface3,
                width: 1.5,
              ),
            ),
            alignment: Alignment.center,
            child: ExcludeSemantics(
              child: row.number == null
                  ? const Icon(
                      Icons.bedtime_rounded,
                      size: 14,
                      color: AppColors.textMuted,
                    )
                  : Text(
                      '${row.number}',
                      style: monoStyle(
                        size: 12,
                        letterSpacing: 0,
                        color: _tone,
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.label,
                  style: monoStyle(size: 10, letterSpacing: 1.1, color: _tone),
                ),
                const SizedBox(height: 4),
                Text(
                  row.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: row.state == WeekSessionState.rest
                        ? FontWeight.w600
                        : FontWeight.w700,
                    color: row.state == WeekSessionState.rest
                        ? AppColors.textSecondary
                        : AppColors.textPrimary,
                    letterSpacing: -0.2,
                  ),
                ),
              ],
            ),
          ),
          if (onTap != null)
            const Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: AppColors.textMuted,
            ),
        ],
      ),
    );

    if (onTap == null) return content;
    return Pressable(
      onTap: onTap,
      semanticLabel: '${row.label}, ${row.name}',
      child: content,
    );
  }
}
