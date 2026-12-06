import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/polished.dart';
import '../../../core/widgets/type_led.dart';
import '../weekly_quota.dart';

/// The top of the Train tab: which week this is, the count in a sentence,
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
                'THIS WEEK',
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
          label: '${quota.done} of ${quota.target} '
              '${quota.target == 1 ? 'day' : 'days'} trained this week',
          excludeSemantics: true,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${quota.done}',
                  style: const TextStyle(color: AppColors.green),
                ),
                TextSpan(
                  text: ' of ${quota.target} '
                      '${quota.target == 1 ? 'day' : 'days'} trained',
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

/// One day of the schedule as the sheet shows it: the day's name, which
/// stays where it is, and what the day holds, which can be moved.
class ScheduleSheetDay {
  /// "TODAY", "TOMORROW", "FRIDAY".
  final String label;

  /// The workout's name — "Pull Day" — or "Rest day".
  final String name;
  final bool isRest;

  const ScheduleSheetDay({
    required this.label,
    required this.name,
    this.isRest = false,
  });
}

/// The schedule behind the header's link: the next seven days. The days
/// run down the left and stay put; beside them is one list — workouts and
/// days off alike.
///
/// It opens to be read: a workout ends in a chevron and opens its preview.
/// Reorder turns the same list into one that is rearranged by dragging —
/// which is what moves a workout to another day — and Done turns it back.
/// The two are kept apart so that a list full of drag handles never hides
/// that a workout can be opened.
///
/// [onReorder] is told the new arrangement as soon as a drag lands: for
/// each day in order, the index of the item it now holds, counted in the
/// order the sheet opened with. [onOpen] is told which day's workout was
/// tapped, once the sheet has closed.
Future<void> showScheduleSheet(
  BuildContext context, {
  required List<ScheduleSheetDay> days,
  required ValueChanged<List<int>> onReorder,
  required ValueChanged<int> onOpen,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.6),
    builder: (sheetContext) => _ScheduleSheet(
      days: days,
      onReorder: onReorder,
      onOpen: (position) {
        Navigator.of(sheetContext).pop();
        onOpen(position);
      },
    ),
  );
}

class _ScheduleSheet extends StatefulWidget {
  final List<ScheduleSheetDay> days;
  final ValueChanged<List<int>> onReorder;
  final ValueChanged<int> onOpen;

  const _ScheduleSheet({
    required this.days,
    required this.onReorder,
    required this.onOpen,
  });

  @override
  State<_ScheduleSheet> createState() => _ScheduleSheetState();
}

class _ScheduleSheetState extends State<_ScheduleSheet> {
  static const double _rowHeight = 58;

  /// For each day in order, which of the opening items it holds now.
  late final List<int> _order = [
    for (var i = 0; i < widget.days.length; i++) i,
  ];

  /// Whether the list is being rearranged rather than read.
  bool _reordering = false;

  void _reorder(int from, int to) {
    // The list reports the slot before removal; landing below where it
    // started is one earlier once it is out.
    if (to > from) to -= 1;
    if (to == from) return;
    setState(() {
      final moved = _order.removeAt(from);
      _order.insert(to, moved);
    });
    widget.onReorder(List.of(_order));
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final days = widget.days;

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
          const SizedBox(height: 12),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Schedule',
                  style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                    letterSpacing: -0.9,
                  ),
                ),
              ),
              if (days.length > 1)
                _ReorderToggle(
                  reordering: _reordering,
                  onTap: () => setState(() => _reordering = !_reordering),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            _reordering ? 'Drag to reorder.' : 'The next 7 days',
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 14),
          Flexible(
            child: SingleChildScrollView(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // The days: a column that never moves.
                  SizedBox(
                    width: 96,
                    child: Column(
                      children: [
                        for (var i = 0; i < days.length; i++)
                          Container(
                            height: _rowHeight,
                            alignment: Alignment.centerLeft,
                            decoration: const BoxDecoration(
                              border: Border(
                                top: BorderSide(color: AppColors.divider),
                              ),
                            ),
                            child: Text(
                              days[i].label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: monoStyle(
                                size: 10.5,
                                letterSpacing: 1.1,
                                color: i == 0 && days[i].label == 'TODAY'
                                    ? AppColors.accentPrimary
                                    : AppColors.textMuted,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  // What they hold: the list that is rearranged.
                  Expanded(
                    child: ReorderableListView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      buildDefaultDragHandles: false,
                      padding: EdgeInsets.zero,
                      itemCount: _order.length,
                      onReorder: _reorder,
                      proxyDecorator: (child, index, animation) => Material(
                        color: Colors.transparent,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0xA6000000),
                                offset: Offset(0, 14),
                                blurRadius: 30,
                              ),
                            ],
                          ),
                          child: child,
                        ),
                      ),
                      itemBuilder: (context, position) {
                        final day = days[_order[position]];
                        return _ScheduleItem(
                          key: ValueKey(_order[position]),
                          day: day,
                          position: position,
                          height: _rowHeight,
                          reordering: _reordering,
                          // Only a list being read opens a workout: while
                          // it is rearranged, a touch that falls short of
                          // a drag must not lead anywhere.
                          onTap: day.isRest || _reordering
                              ? null
                              : () => widget.onOpen(position),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One item of the list: a workout as a raised block, a day off as quiet
/// words. Read, a workout ends in a chevron and opens its preview; being
/// rearranged, every item ends in the handle it is dragged by, and a long
/// press anywhere on it drags too.
class _ScheduleItem extends StatelessWidget {
  final ScheduleSheetDay day;
  final int position;
  final double height;
  final bool reordering;
  final VoidCallback? onTap;

  const _ScheduleItem({
    super.key,
    required this.day,
    required this.position,
    required this.height,
    required this.reordering,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final block = Container(
      height: 44,
      padding: const EdgeInsets.only(left: 14),
      decoration: BoxDecoration(
        color: day.isRest ? AppColors.surface : AppColors.surface2,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          if (day.isRest) ...[
            const ExcludeSemantics(
              child: Icon(
                Icons.bedtime_rounded,
                size: 14,
                color: Color(0xFF66676E),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(
              day.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: day.isRest
                  ? const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textMuted,
                    )
                  : const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                      letterSpacing: -0.2,
                    ),
            ),
          ),
          if (reordering)
            ReorderableDragStartListener(
              index: position,
              child: Semantics(
                label: 'Drag ${day.name} to another day',
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Icon(
                    Icons.drag_handle_rounded,
                    size: 20,
                    color: day.isRest
                        ? const Color(0xFF66676E)
                        : AppColors.textMuted,
                  ),
                ),
              ),
            )
          else if (!day.isRest)
            const Padding(
              padding: EdgeInsets.only(right: 10),
              child: ExcludeSemantics(
                child: Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: AppColors.textMuted,
                ),
              ),
            ),
        ],
      ),
    );

    final row = Container(
      height: height,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.divider)),
      ),
      child: onTap == null
          ? block
          : Pressable(
              onTap: onTap,
              semanticLabel: 'Preview ${day.name}',
              child: block,
            ),
    );
    if (!reordering) return row;
    return ReorderableDelayedDragStartListener(index: position, child: row);
  }
}

/// The sheet's mode switch: a quiet "Reorder" beside the title, which fills
/// blue and reads "Done" for as long as the list is being rearranged — the
/// skill trees' Edit and Done, for the schedule.
class _ReorderToggle extends StatelessWidget {
  final bool reordering;
  final VoidCallback onTap;

  const _ReorderToggle({required this.reordering, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      semanticLabel: reordering ? 'Done reordering' : 'Reorder the schedule',
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        alignment: Alignment.center,
        child: reordering
            ? Container(
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.accentPrimary,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: const Text(
                  'Done',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.15,
                    color: AppColors.textPrimary,
                  ),
                ),
              )
            : const Padding(
                padding: EdgeInsets.only(left: 12),
                child: Text(
                  'Reorder',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.accentPrimary,
                  ),
                ),
              ),
      ),
    );
  }
}
