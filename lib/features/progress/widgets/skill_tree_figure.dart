import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/type_led.dart';
import 'skill_wheel.dart';

/// Where one tree's steps sit when it is drawn upright: the foundation
/// trunk rising from the bottom, then every branch fanning out above the
/// trunk's last step, each to its own column. Pure geometry, so the figure
/// can paint it and answer taps from the same numbers.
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

  const SkillTreeLayout._({
    required this.points,
    required this.fork,
    required this.branchStarts,
    required this.chosenBranch,
    required this.step,
    required this.nodeRadius,
  });

  /// Room kept above the branches for their names.
  static const double _tipLabelRoom = 30;

  /// Room kept under the first step for the FOUNDATION caption.
  static const double _footRoom = 30;

  factory SkillTreeLayout(WheelFamily family, Size size) {
    final trunk = family.trunk;
    final branches = family.branches;
    final longest = branches.fold<int>(
      0,
      (most, branch) => math.max(most, branch.steps.length),
    );
    final intervals =
        math.max(1, (trunk.isEmpty ? 0 : trunk.length - 1) + longest);
    final topRoom = branches.isEmpty ? 16.0 : _tipLabelRoom;
    final room = math.max(0.0, size.height - topRoom - _footRoom);
    final step = (room / intervals).clamp(10.0, 64.0);
    final drawn = step * intervals;
    final foot = topRoom + (room - drawn) / 2 + drawn;
    final cx = size.width / 2;

    final points = <Offset>[
      for (var i = 0; i < trunk.length; i++) Offset(cx, foot - step * i),
    ];
    final fork = points.isEmpty ? Offset(cx, foot) : points.last;

    final starts = <int>[];
    for (var j = 0; j < branches.length; j++) {
      starts.add(points.length);
      final steps = branches[j].steps;
      // One column per branch; a lone branch carries straight on up.
      final tipX =
          branches.length == 1 ? cx : size.width * (j + 0.5) / branches.length;
      for (var k = 1; k <= steps.length; k++) {
        // The branch leaves the trunk quickly and straightens toward its
        // column, so neighbours part early instead of running together.
        final across = math.pow(k / steps.length, 0.6).toDouble();
        points.add(Offset(
          fork.dx + (tipX - fork.dx) * across,
          fork.dy - step * k,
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
/// its steps and named at its tip. Steps carry no names here — the list
/// underneath names them. The branch being travelled is drawn
/// solid, the others as outlines. Tapping a step reports it through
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
    if (active != null) parts.add('Training ${active.name}');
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

    void link(Offset a, Offset b, {required bool lit, required bool route}) {
      canvas.drawLine(
        a,
        b,
        Paint()
          ..color =
              lit ? AppColors.green : (route ? _ahead : AppColors.surface3)
          ..strokeWidth = lit || route ? 2 : 1.5
          ..strokeCap = StrokeCap.round,
      );
    }

    // ── Links, under every node.
    for (var i = 1; i < trunkLength; i++) {
      link(
        points[i - 1],
        points[i],
        lit: _travelled(flat[i - 1].state) && _travelled(flat[i].state),
        route: true,
      );
    }
    for (var j = 0; j < family.branches.length; j++) {
      final start = layout.branchStarts[j];
      final count = family.branches[j].steps.length;
      final chosen = j == layout.chosenBranch;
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
          route: chosen,
        );
      }
    }

    // ── Nodes.
    final onRoute = List<bool>.filled(flat.length, false);
    for (var i = 0; i < trunkLength; i++) {
      onRoute[i] = true;
    }
    final chosen = layout.chosenBranch;
    if (chosen != null) {
      final start = layout.branchStarts[chosen];
      for (var k = 0; k < family.branches[chosen].steps.length; k++) {
        onRoute[start + k] = true;
      }
    }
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
          if (onRoute[i]) {
            canvas.drawCircle(p, r, Paint()..color = _ahead);
          } else {
            // Another branch: an outline, so it reads as there but not
            // yours.
            canvas.drawCircle(p, r, Paint()..color = AppColors.bg);
            canvas.drawCircle(
              p,
              r - 0.75,
              Paint()
                ..color = _ahead
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.5,
            );
          }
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
    for (var j = 0; j < family.branches.length; j++) {
      final branch = family.branches[j];
      final tip = points[layout.branchStarts[j] + branch.steps.length - 1];
      final isChosen = j == layout.chosenBranch;
      final column = size.width / family.branches.length;
      final name = _text(
        branch.label,
        TextStyle(
          fontSize: 13,
          fontWeight: isChosen ? FontWeight.w800 : FontWeight.w700,
          letterSpacing: -0.1,
          color: isChosen ? AppColors.textPrimary : AppColors.textSecondary,
        ),
        maxWidth: math.max(column - 6, 60),
      );
      double left(TextPainter painter) => (tip.dx - painter.width / 2)
          .clamp(4.0, math.max(4.0, size.width - painter.width - 4));
      name.paint(canvas, Offset(left(name), tip.dy - r - 8 - name.height));
    }

    final caption = monoStyle(size: 10, letterSpacing: 1.2);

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
      (layout.points.isNotEmpty &&
          old.layout.points.last != layout.points.last);
}
