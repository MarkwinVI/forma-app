import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/type_led.dart';
import 'skill_wheel.dart';

/// How hard a stretch of a tree is, as the tree view names it.
enum SkillLevel {
  beginner('BEGINNER'),
  intermediate('INTERMEDIATE'),
  advanced('ADVANCED'),
  elite('ELITE');

  final String caption;
  const SkillLevel(this.caption);

  /// The level of a step rated [chartLevel] on the progression charts'
  /// scale of 1 to 16. The charts cut theirs at 5, 9 and 13, with a ceiling
  /// far above these trees; cut there, nearly every step here would be a
  /// beginner's. These cuts spread the same ratings over what the trees
  /// hold: 1 and 2 are beginner, 3 to 5 intermediate, 6 to 8 advanced, 9
  /// and up elite.
  static SkillLevel of(int chartLevel) => switch (chartLevel) {
        <= 2 => beginner,
        <= 5 => intermediate,
        <= 8 => advanced,
        _ => elite,
      };
}

/// One level's stretch of a drawn tree.
class SkillLevelBand {
  final SkillLevel level;

  /// The heights the level runs between: half a row above its highest
  /// step and half a row below its lowest.
  final double top;
  final double bottom;

  /// Whether the step in training is in this level.
  final bool current;

  const SkillLevelBand({
    required this.level,
    required this.top,
    required this.bottom,
    required this.current,
  });
}

/// Where one tree's steps sit when it is drawn upright: the foundation
/// trunk rising from the bottom, then every branch fanning out above the
/// trunk's last step, each to its own column. Where the steps' chart
/// level is known, height means difficulty: every step sits inside its level,
/// and the levels stack from the foot. Each is named down the left edge,
/// with a dotted line where one gives way to the next; the tree keeps the
/// whole width. Pure geometry, so the figure can paint
/// it and answer taps from the same numbers.
class SkillTreeLayout {
  /// The centre of every step, by its index in [WheelFamily.flat].
  final List<Offset> points;

  /// Where the branches leave from: the trunk's last step, or the foot of
  /// the figure for a tree with no trunk.
  final Offset fork;

  /// For every branch, the flat index of its first step.
  final List<int> branchStarts;

  /// The branch being travelled — the one holding the step in training,
  /// else the one reached furthest. Null while the tree is still on its
  /// trunk, where no branch has been taken yet.
  final int? chosenBranch;

  /// The vertical distance between two steps.
  final double step;

  /// A node's radius at this size.
  final double nodeRadius;

  /// The levels the tree passes through, lowest first. Empty where the
  /// steps' chart level is not known.
  final List<SkillLevelBand> bands;

  const SkillTreeLayout._({
    required this.points,
    required this.fork,
    required this.branchStarts,
    required this.chosenBranch,
    required this.step,
    required this.nodeRadius,
    required this.bands,
  });

  /// Room kept above the branches for their names.
  static const double _tipLabelRoom = 30;

  /// Room kept under the first step for the FOUNDATION caption.
  static const double _footRoom = 30;

  factory SkillTreeLayout(WheelFamily family, Size size) {
    final trunk = family.trunk;
    final branches = family.branches;
    final flat = family.flat;
    final levelled = flat.isNotEmpty && flat.any((n) => n.chartLevel != null);

    // ── Which row each step stands on, counted up from the foot. Without
    // levels a step is one row above the step before it. With them, each
    // level is as many rows as its fullest route needs, and a step stands
    // on the next free row of its own level — so a branch that starts hard
    // starts high.
    final trunkRows = <double>[];
    final branchRows = <List<double>>[];
    final levelBase = List<double>.filled(SkillLevel.values.length, 0);
    final levelRows = List<int>.filled(SkillLevel.values.length, 0);
    // A tree with no trunk forks from the foot, a row below its first steps.
    final lift = trunk.isEmpty ? 1.0 : 0.0;
    if (!levelled) {
      for (var i = 0; i < trunk.length; i++) {
        trunkRows.add(i.toDouble());
      }
      final forkRow = trunk.isEmpty ? 0.0 : trunk.length - 1.0;
      for (final branch in branches) {
        branchRows.add([
          for (var k = 1; k <= branch.steps.length; k++) forkRow + k,
        ]);
      }
    } else {
      // A step is never drawn below the one before it, whatever its number.
      List<int> levelsOf(List<WheelNode> steps, int from) {
        var level = from;
        return [
          for (final step in steps)
            level = math.max(
              level,
              step.chartLevel == null
                  ? level
                  : SkillLevel.of(step.chartLevel!).index,
            ),
        ];
      }

      final trunkLevels = levelsOf(trunk, 0);
      final afterTrunk = trunkLevels.isEmpty ? 0 : trunkLevels.last;
      final branchLevels = [
        for (final branch in branches) levelsOf(branch.steps, afterTrunk),
      ];
      final trunkCount = List<int>.filled(SkillLevel.values.length, 0);
      for (final level in trunkLevels) {
        trunkCount[level]++;
      }
      for (var l = 0; l < levelRows.length; l++) {
        var most = 0;
        for (final levels in branchLevels) {
          most = math.max(most, levels.where((x) => x == l).length);
        }
        levelRows[l] = trunkCount[l] + most;
      }
      var base = lift;
      for (var l = 0; l < levelRows.length; l++) {
        levelBase[l] = base;
        base += levelRows[l];
      }
      final seen = List<int>.filled(SkillLevel.values.length, 0);
      for (final level in trunkLevels) {
        trunkRows.add(levelBase[level] + seen[level]++);
      }
      for (final levels in branchLevels) {
        final taken = List<int>.of(trunkCount);
        branchRows.add([
          for (final level in levels) levelBase[level] + taken[level]++,
        ]);
      }
    }

    var topRow = trunkRows.isEmpty ? 0.0 : trunkRows.last;
    for (final rows in branchRows) {
      if (rows.isNotEmpty) topRow = math.max(topRow, rows.last);
    }
    final intervals = math.max(1.0, topRow);
    final topRoom = branches.isEmpty ? 16.0 : _tipLabelRoom;
    final room = math.max(0.0, size.height - topRoom - _footRoom);
    final step = (room / intervals).clamp(10.0, 64.0);
    final drawn = step * intervals;
    final foot = topRoom + (room - drawn) / 2 + drawn;
    final cx = size.width / 2;
    double heightOf(double row) => foot - step * row;

    final points = <Offset>[
      for (final row in trunkRows) Offset(cx, heightOf(row)),
    ];
    final fork = points.isEmpty ? Offset(cx, foot) : points.last;
    final forkRow = trunkRows.isEmpty ? 0.0 : trunkRows.last;

    final starts = <int>[];
    for (var j = 0; j < branches.length; j++) {
      starts.add(points.length);
      final rows = branchRows[j];
      // One column per branch; a lone branch carries straight on up.
      final tipX =
          branches.length == 1 ? cx : size.width * (j + 0.5) / branches.length;
      for (final row in rows) {
        // The branch leaves the trunk quickly and straightens toward its
        // column, so neighbours part early instead of running together.
        final across =
            math.pow((row - forkRow) / (rows.last - forkRow), 0.6).toDouble();
        points.add(Offset(
          fork.dx + (tipX - fork.dx) * across,
          heightOf(row),
        ));
      }
    }

    final bands = <SkillLevelBand>[];
    if (levelled) {
      final activeAt = flat.indexWhere((n) => n.state == WheelNodeState.active);
      for (var l = 0; l < levelRows.length; l++) {
        if (levelRows[l] == 0) continue;
        final top = heightOf(levelBase[l] + levelRows[l] - 0.5);
        final bottom = heightOf(levelBase[l] - 0.5);
        bands.add(SkillLevelBand(
          level: SkillLevel.values[l],
          top: top,
          bottom: bottom,
          current: activeAt >= 0 &&
              points[activeAt].dy > top &&
              points[activeAt].dy < bottom,
        ));
      }
    }

    int? chosen;
    for (var j = 0; j < branches.length && chosen == null; j++) {
      if (branches[j].steps.any((n) => n.state == WheelNodeState.active)) {
        chosen = j;
      }
    }
    if (chosen == null) {
      var furthest = 0;
      for (var j = 0; j < branches.length; j++) {
        final reached =
            branches[j].steps.lastIndexWhere((n) => n.state.isCleared) + 1;
        if (reached > furthest) {
          furthest = reached;
          chosen = j;
        }
      }
    }

    return SkillTreeLayout._(
      points: points,
      fork: fork,
      branchStarts: starts,
      chosenBranch: chosen,
      step: step,
      nodeRadius: (step * 0.17).clamp(3.5, 6.5),
      bands: bands,
    );
  }

  /// The step drawn nearest [position], if one is within a finger's reach.
  int? stepAt(Offset position) {
    int? nearest;
    var best = 26.0 * 26.0;
    for (var i = 0; i < points.length; i++) {
      final d = (points[i] - position).distanceSquared;
      if (d < best) {
        best = d;
        nearest = i;
      }
    }
    return nearest;
  }
}

/// One skill tree drawn as a tree: the foundation steps everyone climbs as
/// the trunk, rising from the bottom, then the branches, each as tall as
/// its steps and named at its tip. Where chart levels are known, every step
/// sits in its level; the levels, Beginner to Elite, are named down the
/// left edge with a dotted line between one and the next. Steps carry no
/// names here — the list underneath names them. Every branch is drawn
/// alike, and like the trunk; a step's own state is what marks it. Tapping a step reports it through
/// [onNodeTap], the same as tapping its row in the list underneath.
class SkillTreeFigure extends StatelessWidget {
  final WheelFamily family;

  /// The step the list underneath rests on, by flat index. It wears a ring
  /// when it is not the step in training.
  final int focus;

  final void Function(int flatIndex)? onNodeTap;

  const SkillTreeFigure({
    super.key,
    required this.family,
    required this.focus,
    this.onNodeTap,
  });

  String get _spokenSummary {
    final parts = <String>['${family.title} tree'];
    if (family.trunk.isNotEmpty) {
      parts.add('${family.trunk.length} foundation steps');
    }
    if (family.branches.isNotEmpty) {
      parts.add(
        '${family.branches.length} branches: '
        '${family.branches.map((b) => '${b.label}, ${b.steps.length} steps').join('; ')}',
      );
    }
    final active =
        family.flat.where((n) => n.state == WheelNodeState.active).firstOrNull;
    if (active != null) {
      final chartLevel = active.chartLevel;
      parts.add(
        chartLevel == null
            ? 'Training ${active.name}'
            : 'Training ${active.name}, '
                '${SkillLevel.of(chartLevel).name} level',
      );
    }
    return '${parts.join('. ')}.';
  }

  @override
  Widget build(BuildContext context) {
    // Labels follow the reader's text size, up to the point where they
    // would start to run into each other.
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final layout = SkillTreeLayout(family, size);
        return Semantics(
          image: true,
          label: _spokenSummary,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: onNodeTap == null
                ? null
                : (details) {
                    final hit = layout.stepAt(details.localPosition);
                    if (hit != null) onNodeTap!(hit);
                  },
            child: CustomPaint(
              size: size,
              painter: _TreePainter(
                family: family,
                layout: layout,
                focus: focus,
                scaler: scaler,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TreePainter extends CustomPainter {
  final WheelFamily family;
  final SkillTreeLayout layout;
  final int focus;
  final TextScaler scaler;

  _TreePainter({
    required this.family,
    required this.layout,
    required this.focus,
    required this.scaler,
  });

  /// How far in from the left edge the level names stand, and from both
  /// edges the dotted lines between levels run.
  static const _levelEdge = 10.0;

  /// The least room a level's name is written in: about three letters
  /// and the mark that it was cut.
  static const _leastLevelName = 28.0;

  /// A step still ahead on the trunk or the travelled branch.
  static const _ahead = Color(0xFF6A6A72);

  static bool _travelled(WheelNodeState state) =>
      state.isCleared || state == WheelNodeState.active;

  TextPainter _text(
    String text,
    TextStyle style, {
    double maxWidth = double.infinity,
  }) {
    return TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: math.max(0, maxWidth));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final flat = family.flat;
    final points = layout.points;
    final trunkLength = family.trunk.length;
    final r = layout.nodeRadius;

    void link(Offset a, Offset b, {required bool lit}) {
      canvas.drawLine(
        a,
        b,
        Paint()
          ..color = lit ? AppColors.green : AppColors.surface3
          ..strokeWidth = lit ? 2 : 1.5
          ..strokeCap = StrokeCap.round,
      );
    }

    final caption = monoStyle(size: 10, letterSpacing: 1.2);

    // Where each branch's name goes, above its tip.
    final branchNames = <(TextPainter, Offset)>[];
    for (var j = 0; j < family.branches.length; j++) {
      final branch = family.branches[j];
      final tip = points[layout.branchStarts[j] + branch.steps.length - 1];
      final column = size.width / family.branches.length;
      final name = _text(
        branch.label,
        const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.1,
          color: AppColors.textSecondary,
        ),
        maxWidth: math.max(column - 6, 60),
      );
      // Clear of the level names down the edge, where there are any.
      final edge = layout.bands.isEmpty ? 4.0 : _levelEdge + 18;
      final left = (tip.dx - name.width / 2)
          .clamp(edge, math.max(edge, size.width - name.width - 4))
          .toDouble();
      branchNames.add((name, Offset(left, tip.dy - r - 8 - name.height)));
    }
    // ── The levels: each one's name written up along the left edge,
    // beside the stretch of the tree it covers, and a faint dotted line
    // across the page where one level gives way to the next. A level too
    // short for even a cut name goes unnamed, and no line is drawn until a name
    // has been: the first name on the page has nothing under it.
    final dot = Paint()..color = AppColors.textPrimary.withValues(alpha: 0.16);
    var named = false;
    for (final band in layout.bands) {
      if (named) {
        for (var x = _levelEdge; x <= size.width - _levelEdge; x += 7) {
          final at = Offset(x, band.bottom);
          // The line breaks around a branch's name instead of running
          // through it.
          if (branchNames.any(
            (entry) => (entry.$2 & entry.$1.size).inflate(5).contains(at),
          )) {
            continue;
          }
          canvas.drawCircle(at, 0.9, dot);
        }
      }
      // A name is centred on its level and kept inside it, clear of the
      // dotted lines. The highest and lowest levels have no line on their
      // outer side, only the empty margin of the page, so their names may
      // run out into it: a one-step level at the top of a tree still gets
      // its whole name.
      final highest = identical(band, layout.bands.last);
      final lowest = identical(band, layout.bands.first);
      final top = highest ? 2.0 : math.max(band.top, 2.0) + 4;
      final bottom =
          lowest ? size.height - 2 : math.min(band.bottom, size.height - 2) - 4;
      // A name too long for the room it has is cut short, at the same size
      // as the others. A level with no room for a few letters goes unnamed.
      final room = bottom - top;
      if (room < _leastLevelName) continue;
      final name = _text(
        band.level.caption,
        monoStyle(size: 9, letterSpacing: 1.2, color: AppColors.textMuted),
        maxWidth: room,
      );
      named = true;
      final half = name.width / 2;
      final centre = ((band.top + band.bottom) / 2)
          .clamp(top + half, math.max(top + half, bottom - half))
          .toDouble();
      canvas
        ..save()
        ..translate(_levelEdge, centre + half)
        ..rotate(-math.pi / 2);
      name.paint(canvas, Offset.zero);
      canvas.restore();
    }

    // ── Links, under every node.
    for (var i = 1; i < trunkLength; i++) {
      link(
        points[i - 1],
        points[i],
        lit: _travelled(flat[i - 1].state) && _travelled(flat[i].state),
      );
    }
    for (var j = 0; j < family.branches.length; j++) {
      final start = layout.branchStarts[j];
      final count = family.branches[j].steps.length;
      for (var k = 0; k < count; k++) {
        final fromFork = k == 0;
        // A branch's first link leaves the trunk's last step; with no trunk
        // there is no step behind it to have been travelled.
        final behindTravelled = fromFork
            ? trunkLength > 0 && _travelled(flat[trunkLength - 1].state)
            : _travelled(flat[start + k - 1].state);
        link(
          fromFork ? layout.fork : points[start + k - 1],
          points[start + k],
          lit: behindTravelled && _travelled(flat[start + k].state),
        );
      }
    }

    // ── Nodes.
    // Every branch is drawn alike, and like the trunk: the
    // states of its steps are what set the one in training apart.
    int? activeIndex;
    for (var i = 0; i < flat.length; i++) {
      final p = points[i];
      switch (flat[i].state) {
        case WheelNodeState.active:
          activeIndex = i;
          canvas.drawCircle(p, r * 2.3, Paint()..color = AppColors.accentGlow);
          canvas.drawCircle(
              p, r * 1.35, Paint()..color = AppColors.accentPrimary);
        case WheelNodeState.mastered:
          canvas.drawCircle(p, r, Paint()..color = AppColors.green);
        case WheelNodeState.available:
          canvas.drawCircle(p, r, Paint()..color = AppColors.textPrimary);
        case WheelNodeState.locked:
          canvas.drawCircle(p, r, Paint()..color = _ahead);
      }
    }
    if (focus >= 0 && focus < flat.length && focus != activeIndex) {
      canvas.drawCircle(
        points[focus],
        r + 4.5,
        Paint()
          ..color = AppColors.textPrimary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }

    // ── Branch names, each above its tip.
    for (final (name, at) in branchNames) {
      name.paint(canvas, at);
    }

    // ── The trunk's name, under its first step.
    final foot = trunkLength > 0 ? points.first : layout.fork;
    final start = _text('FOUNDATION', caption);
    start.paint(canvas, Offset(foot.dx - start.width / 2, foot.dy + r + 9));
  }

  @override
  bool shouldRepaint(covariant _TreePainter old) =>
      old.family != family ||
      old.focus != focus ||
      old.scaler != scaler ||
      old.layout.points.length != layout.points.length ||
      old.layout.step != layout.step ||
      old.layout.bands.length != layout.bands.length ||
      (layout.points.isNotEmpty &&
          old.layout.points.last != layout.points.last);
}
