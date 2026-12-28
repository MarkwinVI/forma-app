import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/format/dates.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/polished.dart';
import '../../../core/widgets/type_led.dart';
import '../../../data/models/workout_history_model.dart';
import '../../data/workout_calendar_metrics.dart';
import '../insights_metrics.dart';
import '../performance_overview.dart';
import 'muscle_body_map.dart';
import 'skill_wheel_panels.dart';

/// Insights: the sheet under the skill wheel. Trends lead, because the sheet
/// rests at half height and they are what fits; Activity (the week streak
/// and the year) and Muscles worked follow once it is pulled up.
///
/// [controller] is the sheet's scroll controller, so dragging the panel
/// raises the sheet over the wheel.
class InsightsPanel extends StatefulWidget {
  final PerformanceOverview overview;
  final List<PastWorkout> workouts;

  /// Draws the muscle map on the female figure instead of the male one.
  final bool femaleFigure;
  final DateTime now;
  final double bottomInset;
  final ScrollController? controller;

  /// Whether the sheet is fully up — turns the header chevron over.
  final bool expanded;

  /// Raises the sheet, or lowers it when [expanded]. Null hides the chevron.
  final VoidCallback? onToggle;

  /// Put on the Activity section so the resting streak bar can scroll to it.
  final GlobalKey? activityKey;

  const InsightsPanel({
    super.key,
    required this.overview,
    required this.workouts,
    this.femaleFigure = false,
    required this.now,
    required this.bottomInset,
    this.controller,
    this.expanded = false,
    this.onToggle,
    this.activityKey,
  });

  @override
  State<InsightsPanel> createState() => _InsightsPanelState();
}

class _InsightsPanelState extends State<InsightsPanel> {
  static const _rangeKey = 'insights_muscle_range';

  late WorkoutCalendarMetrics _metrics = _buildMetrics();
  MuscleRange _range = MuscleRange.initial;

  /// Sets per muscle for [_range], kept between builds: the sheet rebuilds
  /// as it is dragged and the count walks every saved workout.
  late List<MuscleSets> _muscleRows = _buildMuscleRows();

  @override
  void initState() {
    super.initState();
    _restoreRange();
  }

  @override
  void didUpdateWidget(covariant InsightsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.workouts, widget.workouts) ||
        oldWidget.now != widget.now) {
      _metrics = _buildMetrics();
      _muscleRows = _buildMuscleRows();
    }
  }

  List<MuscleSets> _buildMuscleRows() {
    final period = _range.resolve(widget.now);
    return buildMuscleSets(
      workouts: widget.workouts,
      from: period.from,
      to: period.to,
    );
  }

  void _applyRange(MuscleRange range) {
    _range = range;
    _muscleRows = _buildMuscleRows();
  }

  WorkoutCalendarMetrics _buildMetrics() =>
      WorkoutCalendarMetrics(workouts: widget.workouts, now: widget.now);

  /// The period last looked at comes back; a failed read is the default.
  Future<void> _restoreRange() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final range = MuscleRange.decode(prefs.getString(_rangeKey));
      if (mounted && range != _range) setState(() => _applyRange(range));
    } catch (_) {}
  }

  void _setRange(MuscleRange range) {
    if (range == _range) return;
    setState(() => _applyRange(range));
    SharedPreferences.getInstance()
        .then((prefs) => prefs.setString(_rangeKey, range.encode()))
        .catchError((Object _) => false);
  }

  Future<void> _openMoreRanges() async {
    final picked = await showModalBottomSheet<MuscleRange>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MuscleRangeSheet(current: _range, now: widget.now),
    );
    if (picked != null && mounted) _setRange(picked);
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      controller: widget.controller,
      padding: EdgeInsets.fromLTRB(22, 8, 22, widget.bottomInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.controller != null)
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
          _header(),
          // Until two sessions can be compared there is nothing to read in
          // the trends, however many workouts are saved.
          if (!widget.overview.hasComparisons) ...[
            const Text(
              'No trends yet. They show up after your first few workouts.',
              style: TextStyle(
                fontSize: 15,
                height: 22 / 15,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 12),
          ],
          Text(
            'LAST SESSION VS PREVIOUS',
            style: monoStyle(size: 10.5, letterSpacing: 1.35),
          ),
          PerformanceTrends(overview: widget.overview),
          KeyedSubtree(
            key: widget.activityKey,
            child: _ActivitySection(metrics: _metrics),
          ),
          _MusclesSection(
            rows: _muscleRows,
            female: widget.femaleFigure,
            range: _range,
            onRange: _setRange,
            onMore: _openMoreRanges,
          ),
        ],
      ),
    );
  }

  Widget _header() {
    final onToggle = widget.onToggle;
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          const Expanded(child: _SectionTitle('Trends')),
          if (onToggle != null)
            Pressable(
              onTap: onToggle,
              semanticLabel:
                  widget.expanded ? 'Collapse insights' : 'Show all insights',
              child: SizedBox(
                width: 44,
                height: 44,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: const BoxDecoration(
                      color: AppColors.surface,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      widget.expanded
                          ? Icons.keyboard_arrow_down_rounded
                          : Icons.keyboard_arrow_up_rounded,
                      size: 20,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The strip above the tab bar while the sheet rests: the week streak, and
/// with it the hint that the sheet holds more than trends. Tapping it opens
/// the sheet at Activity.
class InsightsStreakBar extends StatelessWidget {
  final List<PastWorkout> workouts;
  final DateTime now;
  final VoidCallback onTap;

  const InsightsStreakBar({
    super.key,
    required this.workouts,
    required this.now,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final streak =
        WorkoutCalendarMetrics(workouts: workouts, now: now).currentStreakWeeks;
    final running = streak > 0;
    final label = running ? '$streak-week streak' : 'No streak yet';
    return Pressable(
      onTap: onTap,
      semanticLabel: '$label. Show week streak and activity',
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 22),
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.divider)),
        ),
        child: Row(
          children: [
            Icon(
              Icons.local_fire_department_rounded,
              size: 18,
              color: running ? AppColors.green : const Color(0xFF62636B),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color:
                      running ? AppColors.textPrimary : AppColors.textSecondary,
                ),
              ),
            ),
            const Icon(
              Icons.keyboard_arrow_up_rounded,
              size: 18,
              color: AppColors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

/// A section's name inside the sheet: Insights, Activity, Muscles worked.
class _SectionTitle extends StatelessWidget {
  final String text;

  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 21,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.42,
          height: 26 / 21,
          color: AppColors.textPrimary,
        ),
      ),
    );
  }
}

// ── Activity ──────────────────────────────────────────────────────────

/// The day cell's fill: nothing logged, then trained. One green, whatever
/// the size of the session, so the grid needs no legend.
const _activityColors = [Color(0xFF232327), AppColors.green];

/// The week streak said large, then the whole year a day at a time.
class _ActivitySection extends StatelessWidget {
  final WorkoutCalendarMetrics metrics;

  const _ActivitySection({required this.metrics});

  @override
  Widget build(BuildContext context) {
    final streak = metrics.currentStreakWeeks;
    final best = metrics.bestStreakWeeks;
    final sessions = metrics.sessionsSince(_YearGrid.firstDay(metrics.now));
    final running = streak > 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 34),
        const _SectionTitle('Activity'),
        const SizedBox(height: 4),
        Text(
          sessions == 1
              ? '1 session in the last 12 months'
              : '$sessions sessions in the last 12 months',
          style: const TextStyle(
            fontSize: 14,
            height: 20 / 14,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 16),
        Semantics(
          label: running ? '$streak week streak' : 'No week streak yet',
          excludeSemantics: true,
          child: Row(
            children: [
              Icon(
                Icons.local_fire_department_rounded,
                size: 32,
                color: running ? AppColors.green : const Color(0xFF62636B),
              ),
              const SizedBox(width: 8),
              Text(
                '$streak',
                style: TextStyle(
                  fontSize: 44,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1.6,
                  height: 1,
                  color:
                      running ? AppColors.textPrimary : AppColors.textSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'week streak',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                        height: 22 / 16,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    if (best > 0)
                      Text(
                        best == 1 ? 'Best 1 week' : 'Best $best weeks',
                        style: const TextStyle(
                          fontSize: 13,
                          height: 18 / 13,
                          color: AppColors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        _YearGrid(metrics: metrics),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  final Color color;

  const _Swatch(this.color);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 12,
      height: 12,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(4),
      ),
    );
  }
}

/// The current year as a grid, one column a week (Monday on top), scrolled
/// sideways. It opens on the current week; days still ahead are faint and
/// today is outlined.
class _YearGrid extends StatelessWidget {
  final WorkoutCalendarMetrics metrics;

  const _YearGrid({required this.metrics});

  static const cell = 20.0;
  static const gap = 4.0;
  static const labelHeight = 18.0;

  /// Columns shown: the current week and the 52 before it, so the grid
  /// always reaches a full year back and a new year changes nothing.
  static const weeks = 53;

  /// Monday of the oldest week on the grid.
  static DateTime firstDay(DateTime now) {
    final thisWeek = WorkoutCalendarMetrics.weekStartOf(now);
    return DateTime(
      thisWeek.year,
      thisWeek.month,
      thisWeek.day - (weeks - 1) * 7,
    );
  }

  @override
  Widget build(BuildContext context) {
    final today = WorkoutCalendarMetrics.dayOf(metrics.now);
    final firstWeek = firstDay(today);

    const pitch = cell + gap;
    const width = weeks * pitch - gap;
    const height = labelHeight + 7 * pitch - gap;

    final trained = {
      for (final workout in metrics.workouts)
        WorkoutCalendarMetrics.dayOf(workout.loggedAt),
    };
    // 1 for a day with a saved session, 0 without.
    final levels = <int>[
      for (var i = 0; i < weeks * 7; i++)
        trained.contains(
          DateTime(firstWeek.year, firstWeek.month, firstWeek.day + i),
        )
            ? 1
            : 0,
    ];
    final todayIndex = (weeks - 1) * 7 + today.weekday - 1;

    // A label over the week each month starts in. January carries its
    // year, because the grid usually spans two.
    final monthLabels = <int, String>{};
    for (
      var month = DateTime(firstWeek.year, firstWeek.month + 1);
      !month.isAfter(today);
      month = DateTime(month.year, month.month + 1)
    ) {
      final name = FormaDates.monthShort(context, month).toUpperCase();
      monthLabels[_weeksBetween(
        firstWeek,
        WorkoutCalendarMetrics.weekStartOf(month),
      )] = month.month == 1 ? '$name ${month.year}' : name;
    }

    final sessions = metrics.sessionsSince(firstWeek);
    return Semantics(
      label: 'Training days in the last 12 months, '
          '${sessions == 1 ? '1 session' : '$sessions sessions'}',
      child: SizedBox(
        height: height,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Weekday initials for every other row. They sit outside the
            // scroller, so they stay put while the weeks move.
            ExcludeSemantics(
              child: SizedBox(
                width: 18,
                child: Stack(
                  children: [
                    for (final (row, letter) in const [
                      (0, 'M'),
                      (2, 'W'),
                      (4, 'F'),
                    ])
                      Positioned(
                        left: 0,
                        top: labelHeight + row * pitch,
                        height: cell,
                        child: Center(
                          child: Text(
                            letter,
                            style: monoStyle(size: 10, letterSpacing: 1.3),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Expanded(
              // Reversed, so it opens on the newest weeks and older ones
              // are a swipe to the right.
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                reverse: true,
                child: CustomPaint(
                  size: const Size(width, height),
                  painter: _YearGridPainter(
                    levels: levels,
                    todayIndex: todayIndex,
                    monthLabels: monthLabels,
                    labelStyle: monoStyle(size: 10, letterSpacing: 1.3),
                    textDirection: Directionality.of(context),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Whole weeks from one Monday to another. Rounded, because a clock
  /// change makes one of the days between them 23 or 25 hours long.
  static int _weeksBetween(DateTime from, DateTime to) =>
      (to.difference(from).inHours / (24 * 7)).round();
}

class _YearGridPainter extends CustomPainter {
  final List<int> levels;
  final int todayIndex;
  final Map<int, String> monthLabels;
  final TextStyle labelStyle;
  final TextDirection textDirection;

  const _YearGridPainter({
    required this.levels,
    required this.todayIndex,
    required this.monthLabels,
    required this.labelStyle,
    required this.textDirection,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const pitch = _YearGrid.cell + _YearGrid.gap;
    const radius = Radius.circular(5);

    monthLabels.forEach((week, label) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: labelStyle),
        textDirection: textDirection,
      )..layout();
      painter.paint(canvas, Offset(week * pitch, 0));
    });

    final fill = Paint();
    for (var i = 0; i < levels.length; i++) {
      final level = levels[i];
      final rect = Rect.fromLTWH(
        (i ~/ 7) * pitch,
        _YearGrid.labelHeight + (i % 7) * pitch,
        _YearGrid.cell,
        _YearGrid.cell,
      );
      final color = _activityColors[level];
      fill.color = i > todayIndex ? color.withValues(alpha: 0.45) : color;
      canvas.drawRRect(RRect.fromRectAndRadius(rect, radius), fill);
      if (i == todayIndex) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect.deflate(0.75), radius),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = AppColors.accentPrimary,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _YearGridPainter oldDelegate) =>
      oldDelegate.todayIndex != todayIndex ||
      oldDelegate.levels.length != levels.length ||
      !_sameLevels(oldDelegate.levels, levels);

  static bool _sameLevels(List<int> a, List<int> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

// ── Muscles worked ────────────────────────────────────────────────────

/// Sets per muscle group over a chosen period: the body, front and back,
/// then every group in a table.
class _MusclesSection extends StatelessWidget {
  final List<MuscleSets> rows;
  final bool female;
  final MuscleRange range;
  final ValueChanged<MuscleRange> onRange;
  final VoidCallback onMore;

  const _MusclesSection({
    required this.rows,
    required this.female,
    required this.range,
    required this.onRange,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final levels = {for (final row in rows) row.muscle: row.level};
    // Filled down the left column first, so the list reads in order.
    final leftCount = (rows.length + 1) ~/ 2;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 34),
        const _SectionTitle('Muscles worked'),
        const SizedBox(height: 14),
        _RangeControl(range: range, onRange: onRange, onMore: onMore),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 20),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            children: [
              ExcludeSemantics(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _Body(
                      side: BodySide.front,
                      female: female,
                      levels: levels,
                    ),
                    const SizedBox(width: 12),
                    _Body(
                      side: BodySide.back,
                      female: female,
                      levels: levels,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              ExcludeSemantics(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'FEWER SETS',
                      style: monoStyle(size: 10, letterSpacing: 1.3),
                    ),
                    const SizedBox(width: 8),
                    for (final color in muscleLevelColors.skip(1)) ...[
                      _Swatch(color),
                      const SizedBox(width: 5),
                    ],
                    const SizedBox(width: 3),
                    Text('MORE',
                        style: monoStyle(size: 10, letterSpacing: 1.3)),
                  ],
                ),
              ),
            ],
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
            constraints: const BoxConstraints(maxWidth: 152),
            child: AspectRatio(
              aspectRatio: MuscleBodyMap.aspectRatio,
              child: MuscleBodyMap(
                side: side,
                female: female,
                levels: levels,
              ),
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
    final sets = row.shownSets;
    final trained = row.sets > 0;
    final color = trained ? AppColors.textPrimary : AppColors.textSecondary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          _Swatch(muscleLevelColors[row.level]),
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
            sets == 1 ? '1 set' : '$sets sets',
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

/// 7, 14 and 30 days a tap away, and More for everything else. Once a
/// period from the sheet is showing, the fourth segment names it.
class _RangeControl extends StatelessWidget {
  final MuscleRange range;
  final ValueChanged<MuscleRange> onRange;
  final VoidCallback onMore;

  const _RangeControl({
    required this.range,
    required this.onRange,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final moreSelected = !range.isQuick;
    final moreLabel =
        !moreSelected ? 'More' : range.preset?.shortLabel ?? 'Custom';
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          for (final preset in MuscleRangePreset.quick) ...[
            Expanded(
              child: _Segment(
                label: preset.shortLabel,
                selected: range.preset == preset,
                onTap: () => onRange(MuscleRange.preset(preset)),
              ),
            ),
            const SizedBox(width: 4),
          ],
          Expanded(
            child: _Segment(
              label: moreLabel,
              semanticLabel: moreSelected
                  ? '$moreLabel, change time range'
                  : 'More time ranges',
              selected: moreSelected,
              chevron: true,
              onTap: onMore,
            ),
          ),
        ],
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  final String label;
  final String? semanticLabel;
  final bool selected;
  final bool chevron;
  final VoidCallback onTap;

  const _Segment({
    required this.label,
    required this.selected,
    required this.onTap,
    this.semanticLabel,
    this.chevron = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.textPrimary : AppColors.textSecondary;
    return Pressable(
      onTap: onTap,
      selected: selected,
      semanticLabel: semanticLabel,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        // 36 tall inside a 4pt track: the track brings the target to 44.
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        // Both states are the same colour and the same shadow at different
        // strengths. Fading from plain transparent (a clear black) or from
        // no shadow at all passes through a darker pill, which reads as a
        // flicker.
        decoration: BoxDecoration(
          color: AppColors.surface2.withValues(alpha: selected ? 1 : 0),
          borderRadius: BorderRadius.circular(9),
          boxShadow: [
            BoxShadow(
              color: Color.fromRGBO(0, 0, 0, selected ? 0.3 : 0),
              offset: const Offset(0, 2),
              blurRadius: 8,
            ),
          ],
        ),
        alignment: Alignment.center,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ),
            if (chevron) ...[
              const SizedBox(width: 2),
              Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: color),
            ],
          ],
        ),
      ),
    );
  }
}

// ── Time range sheet ──────────────────────────────────────────────────

/// The periods that are not one tap away, and two dates for anything else.
/// Pops with the period picked, or nothing when dismissed.
class MuscleRangeSheet extends StatefulWidget {
  final MuscleRange current;
  final DateTime now;

  const MuscleRangeSheet({super.key, required this.current, required this.now});

  @override
  State<MuscleRangeSheet> createState() => _MuscleRangeSheetState();
}

class _MuscleRangeSheetState extends State<MuscleRangeSheet> {
  late DateTime _from;
  late DateTime _to;

  @override
  void initState() {
    super.initState();
    // The fields open on what is showing now, so adjusting one end of the
    // current period is one pick rather than two.
    final shown = widget.current.resolve(widget.now);
    _to = shown.to;
    _from = shown.from ?? DateTime(_to.year, _to.month - 3, _to.day + 1);
  }

  Future<void> _pick({required bool from}) async {
    final today = WorkoutCalendarMetrics.dayOf(widget.now);
    final picked = await showDatePicker(
      context: context,
      initialDate: from ? _from : _to,
      firstDate: DateTime(2020),
      lastDate: today,
      helpText: from ? 'From' : 'To',
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (from) {
        _from = picked;
        if (_to.isBefore(_from)) _to = _from;
      } else {
        _to = picked;
        if (_from.isAfter(_to)) _from = _to;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final custom = widget.current.preset == null;
    return SheetShell(
      title: 'Time range',
      showClose: false,
      footer: Padding(
        padding: const EdgeInsets.fromLTRB(22, 12, 22, 0),
        child: PillButton(
          label: 'Show these dates',
          radius: 16,
          onTap: () => Navigator.of(context)
              .pop(MuscleRange.custom(from: _from, to: _to)),
        ),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 4, 22, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final preset in MuscleRangePreset.more)
              _RangeOption(
                label: preset.label,
                selected: widget.current.preset == preset,
                onTap: () =>
                    Navigator.of(context).pop(MuscleRange.preset(preset)),
              ),
            const SizedBox(height: 22),
            Text(
              'CUSTOM DATES',
              style: monoStyle(
                size: 10.5,
                letterSpacing: 1.35,
                color: custom ? AppColors.accentPrimary : AppColors.textMuted,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _DateField(
                    label: 'From',
                    date: _from,
                    onTap: () => _pick(from: true),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _DateField(
                    label: 'To',
                    date: _to,
                    onTap: () => _pick(from: false),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RangeOption extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _RangeOption({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      selected: selected,
      child: Container(
        constraints: const BoxConstraints(minHeight: 50),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: AppColors.divider)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            if (selected)
              const Icon(
                Icons.check_rounded,
                size: 20,
                color: AppColors.accentPrimary,
              ),
          ],
        ),
      ),
    );
  }
}

class _DateField extends StatelessWidget {
  final String label;
  final DateTime date;
  final VoidCallback onTap;

  const _DateField({
    required this.label,
    required this.date,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final shown = FormaDates.mediumDate(context, date);
    return Pressable(
      onTap: onTap,
      semanticLabel: '$label $shown, change',
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: AppColors.surface2,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              label.toUpperCase(),
              style: monoStyle(size: 10, letterSpacing: 1.3),
            ),
            const SizedBox(height: 4),
            Text(
              shown,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
