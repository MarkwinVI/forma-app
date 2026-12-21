import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../data/models/equipment_model.dart';
import '../../data/models/training_program_model.dart';
import '../progress/insights_metrics.dart';
import '../progress/widgets/muscle_body_map.dart';
import '../progress/widgets/skill_wheel.dart';
import 'program_decisions.dart';

/// The pictures on the loading screen that ends setup, one per decision:
/// one body lit as each split in turn and left on the one picked, the
/// equipment kept and the rest falling away, the five movement patterns levelling out, and the user's
/// own skill wheel building itself.
///
/// Each plays once from the moment it appears and then holds its last
/// frame. They are decoration: the words beside them say the same thing,
/// so the host leaves them out of semantics.

/// The room every scene is given; the scenes draw at this size and scale
/// down together on a screen too narrow for it.
const buildingSceneSize = Size(320, 340);

/// Runs a scene's clock and hands it the seconds since it appeared.
class _SceneClock extends StatefulWidget {
  final double seconds;
  final Widget Function(double t) builder;

  const _SceneClock({required this.seconds, required this.builder});

  @override
  State<_SceneClock> createState() => _SceneClockState();
}

class _SceneClockState extends State<_SceneClock>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (widget.seconds * 1000).round()),
  )..forward();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (_, __) => widget.builder(_controller.value * widget.seconds),
    );
  }
}

/// How far [t] is through the stretch from [start], [length] long, eased.
double _along(
  double t,
  double start,
  double length, [
  Curve curve = Curves.easeOutCubic,
]) =>
    curve.transform(((t - start) / length).clamp(0.0, 1.0));

/// The green check that lands on what was chosen, with a little bounce.
class _Tick extends StatelessWidget {
  final double size;
  final double t;
  final double at;

  const _Tick({required this.size, required this.t, required this.at});

  @override
  Widget build(BuildContext context) {
    return Transform.scale(
      scale: _along(t, at, 0.35, Curves.easeOutBack),
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
          color: AppColors.green,
          shape: BoxShape.circle,
        ),
        child:
            Icon(Icons.check_rounded, size: size * 0.64, color: AppColors.bg),
      ),
    );
  }
}

// ── 1. The split ────────────────────────────────────────────────────────────

/// One body, front and back, in the drawing Insights uses. Its muscles
/// light up as each split in turn — what the two kinds of workout train —
/// and stay on [split]. Nothing here looks like a choice to tap.
class SplitScene extends StatelessWidget {
  final TrainingProgramType split;

  /// The female figure instead of the male one, as on Insights.
  final bool female;

  const SplitScene({super.key, required this.split, this.female = false});

  static const _showsAt = [0.7, 1.45, 2.2];
  static const _landsAt = 2.95;
  static const _fade = 0.25;

  static const _upper = {
    InsightMuscle.lats,
    InsightMuscle.shoulders,
    InsightMuscle.chest,
    InsightMuscle.abdominals,
    InsightMuscle.biceps,
    InsightMuscle.triceps,
    InsightMuscle.upperBack,
    InsightMuscle.forearms,
    InsightMuscle.lowerBack,
  };
  static const _lower = {
    InsightMuscle.quads,
    InsightMuscle.glutes,
    InsightMuscle.hamstrings,
    InsightMuscle.calves,
  };
  static const _push = {
    InsightMuscle.chest,
    InsightMuscle.shoulders,
    InsightMuscle.triceps,
    InsightMuscle.quads,
  };
  static const _pull = {
    InsightMuscle.lats,
    InsightMuscle.upperBack,
    InsightMuscle.biceps,
    InsightMuscle.forearms,
    InsightMuscle.lowerBack,
    InsightMuscle.glutes,
    InsightMuscle.hamstrings,
  };

  /// Each split, with what its front figure and its back figure light.
  static final _options = [
    (
      TrainingProgramType.fullBody,
      'Full body',
      _levels({..._upper, ..._lower}),
      _levels({..._upper, ..._lower}),
    ),
    (
      TrainingProgramType.pushPull,
      'Push / pull',
      _levels(_push),
      _levels(_pull)
    ),
    (
      TrainingProgramType.upperLower,
      'Upper / lower',
      _levels(_upper),
      _levels(_lower),
    ),
  ];

  static Map<InsightMuscle, int> _levels(Set<InsightMuscle> lit) =>
      {for (final muscle in lit) muscle: 4};

  @override
  Widget build(BuildContext context) {
    final chosen = _options.indexWhere((option) => option.$1 == split);
    return _SceneClock(
      seconds: 3.6,
      builder: (t) {
        final arrive = _along(t, 0.25, 0.5);
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Opacity(
              opacity: arrive,
              child: Transform.scale(
                scale: 0.94 + 0.06 * arrive,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _figure(BodySide.front, chosen, t),
                    const SizedBox(width: 18),
                    _figure(BodySide.back, chosen, t),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 22),
            SizedBox(height: 44, child: _name(chosen, t)),
          ],
        );
      },
    );
  }

  /// One side of the body. Every lighting is a whole picture, so each new
  /// one fades in over the last and covers it; the chosen one comes back
  /// on top at the end.
  Widget _figure(BodySide side, int chosen, double t) {
    Map<InsightMuscle, int> lit(int index) =>
        side == BodySide.front ? _options[index].$3 : _options[index].$4;
    final layers = <(Map<InsightMuscle, int>, double)>[
      (const {}, 1.0),
      for (var i = 0; i < _options.length; i++)
        (lit(i), _along(t, _showsAt[i], _fade, Curves.linear)),
      (lit(chosen), _along(t, _landsAt, _fade, Curves.linear)),
    ];
    // Nothing under a picture that is fully in can be seen.
    final from = layers.lastIndexWhere((layer) => layer.$2 >= 1);
    return SizedBox(
      width: 150,
      height: 150 / MuscleBodyMap.aspectRatio,
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (final (levels, opacity) in layers.skip(from))
            if (opacity > 0)
              Opacity(
                opacity: opacity,
                child: MuscleBodyMap(
                  side: side,
                  female: female,
                  levels: levels,
                  background: AppColors.bg,
                ),
              ),
        ],
      ),
    );
  }

  /// The split being shown, by name; the chosen one lands with its check.
  Widget _name(int chosen, double t) {
    const style = TextStyle(
      fontSize: 20,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.3,
    );
    final landed = _along(t, _landsAt + 0.2, 0.4, Curves.easeOutBack);
    return Stack(
      alignment: Alignment.center,
      children: [
        for (var i = 0; i < _options.length; i++)
          () {
            final until = i + 1 < _showsAt.length ? _showsAt[i + 1] : _landsAt;
            final shown = _along(t, _showsAt[i], _fade);
            final gone = _along(t, until, 0.2, Curves.easeIn);
            return Opacity(
              opacity: (shown - gone).clamp(0.0, 1.0),
              child: Transform.translate(
                offset: Offset(0, 8 * (1 - shown) - 8 * gone),
                child: Text(
                  _options[i].$2,
                  maxLines: 1,
                  style: style.copyWith(color: AppColors.textSecondary),
                ),
              ),
            );
          }(),
        if (landed > 0)
          Opacity(
            opacity: landed.clamp(0.0, 1.0),
            child: Transform.scale(
              scale: 0.8 + 0.2 * landed,
              child: Container(
                padding: const EdgeInsets.fromLTRB(10, 9, 18, 9),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const _Tick(size: 24, t: 1, at: 0),
                    const SizedBox(width: 10),
                    Text(
                      _options[chosen].$2,
                      maxLines: 1,
                      style: style.copyWith(color: AppColors.textPrimary),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

// ── 2. The equipment ────────────────────────────────────────────────────────

/// What becomes of a tile: the user has it, the program still wants it, or
/// the program does without it.
enum EquipmentTileState { kept, needed, dropped }

/// One tile of the equipment scene: something to train with, pictured as
/// it is on the equipment question.
class EquipmentTile {
  final String label;

  /// The photo; null for bodyweight, which is drawn as the body itself.
  final String? asset;
  final EquipmentTileState state;

  const EquipmentTile(this.label, this.asset, this.state);

  bool get kept => state == EquipmentTileState.kept;
}

/// Gym kit to fill free places with, heaviest first: what a bodyweight
/// program most plainly does without.
const _spare = [
  EquipmentItem.barbell,
  EquipmentItem.dumbbells,
  EquipmentItem.kettlebell,
  EquipmentItem.weightVest,
  EquipmentItem.bands,
  EquipmentItem.parallettes,
  EquipmentItem.rings,
  EquipmentItem.dipBars,
  EquipmentItem.pullUpBar,
];

/// The tiles for an answer. Everything the user has is kept — four large
/// tiles while it fits, rows of three smaller ones past that — and free
/// places hold gym kit that drops away. With nothing at all, bodyweight is
/// what is kept; where the pulling work still wants a bar, the bar stays
/// and says so. A full gym shows the four the program leans on.
List<EquipmentTile> equipmentTiles(EquipmentAnswer equipment) {
  EquipmentTile tile(EquipmentItem item, EquipmentTileState state) =>
      EquipmentTile(
        item == EquipmentItem.bands ? 'Bands' : item.label,
        item.asset,
        state,
      );

  if (equipment.kind == SetupEquipment.fullGym) {
    return [
      for (final item in const [
        EquipmentItem.barbell,
        EquipmentItem.dumbbells,
        EquipmentItem.pullUpBar,
        EquipmentItem.dipBars,
      ])
        tile(item, EquipmentTileState.kept),
    ];
  }

  final owned = equipment.isSome
      ? (equipment.items.toList()..sort((a, b) => a.index - b.index))
      : const <EquipmentItem>[];
  final places = owned.length <= 4 ? 4 : (owned.length + 2) ~/ 3 * 3;
  final tiles = [
    if (owned.isEmpty)
      const EquipmentTile('Bodyweight', null, EquipmentTileState.kept),
    for (final item in owned) tile(item, EquipmentTileState.kept),
  ];
  final wantsBar = needsABar(equipment) && tiles.length < places;
  if (wantsBar) {
    tiles.add(tile(EquipmentItem.pullUpBar, EquipmentTileState.needed));
  }
  for (final item in _spare) {
    if (tiles.length >= places) break;
    if (owned.contains(item)) continue;
    if (wantsBar && item == EquipmentItem.pullUpBar) continue;
    tiles.add(tile(item, EquipmentTileState.dropped));
  }
  return tiles;
}

/// What the user has gets its check; what they do not falls off the page.
class EquipmentScene extends StatelessWidget {
  final EquipmentAnswer equipment;

  const EquipmentScene({super.key, required this.equipment});

  static const _leave = Cubic(0.6, -0.3, 0.8, 0.5);

  /// Bodyweight, pictured: the whole body lit.
  static final _allLit = {
    for (final muscle in InsightMuscle.values) muscle: 4,
  };

  @override
  Widget build(BuildContext context) {
    final tiles = equipmentTiles(equipment);
    final small = tiles.length > 4;
    final side = small ? 100.0 : 150.0;
    final gap = small ? 10.0 : 12.0;
    final columns = small ? 3 : 2;
    // Checks first, in reading order; then what leaves.
    final staying =
        tiles.where((tile) => tile.state != EquipmentTileState.dropped);
    final order = [
      ...staying,
      ...tiles.where((tile) => tile.state == EquipmentTileState.dropped),
    ];
    return ClipRect(
      child: _SceneClock(
        seconds: 3.4,
        builder: (t) => Center(
          child: SizedBox(
            width: columns * side + (columns - 1) * gap,
            child: Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final tile in tiles)
                  _placed(
                    tile,
                    t,
                    at: 0.8 + order.indexOf(tile) * (small ? 0.16 : 0.4),
                    odd: order.indexOf(tile).isOdd,
                    small: small,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _placed(
    EquipmentTile tile,
    double t, {
    required double at,
    required bool odd,
    required bool small,
  }) {
    final body = _tile(tile, t, at: at, small: small);
    switch (tile.state) {
      case EquipmentTileState.kept:
        final bump = _along(t, at, 0.2) - _along(t, at + 0.2, 0.3);
        return Transform.scale(scale: 1 + 0.07 * bump, child: body);
      case EquipmentTileState.needed:
        return body;
      case EquipmentTileState.dropped:
        final gone = _along(t, at - 0.35, 0.7, _leave);
        return Opacity(
          opacity: (1 - gone).clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, 150 * gone),
            child: Transform.rotate(
              angle: (odd ? 0.24 : -0.24) * gone,
              child: body,
            ),
          ),
        );
    }
  }

  Widget _tile(
    EquipmentTile tile,
    double t, {
    required double at,
    required bool small,
  }) {
    final picture = small ? const Size(62, 46) : const Size(104, 78);
    final asset = tile.asset;
    return Container(
      width: small ? 100 : 150,
      height: small ? 100 : 140,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(small ? 16 : 20),
      ),
      child: Stack(
        children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox.fromSize(
                    size: picture,
                    child: asset == null
                        ? MuscleBodyMap(side: BodySide.front, levels: _allLit)
                        : Image.asset(
                            asset,
                            fit: BoxFit.contain,
                            excludeFromSemantics: true,
                          ),
                  ),
                  SizedBox(height: small ? 6 : 10),
                  Text(
                    tile.label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: small ? 12.5 : 14.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (tile.state == EquipmentTileState.kept)
            Positioned(
              right: 8,
              top: 8,
              child: _Tick(size: small ? 20 : 24, t: t, at: at),
            ),
          if (tile.state == EquipmentTileState.needed)
            Positioned(
              left: 8,
              top: 8,
              child: Transform.scale(
                scale: _along(t, at, 0.35, Curves.easeOutBack),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.surface3,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: const Text(
                    'You’ll need',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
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

// ── 3. The balance ──────────────────────────────────────────────────────────

/// The five movement patterns, uneven at first, levelling out under one
/// line.
class BalanceScene extends StatelessWidget {
  const BalanceScene({super.key});

  static const _bars = [
    ('Push', 0.95, 0.35, 1.1),
    ('Pull', 0.3, 1.05, 0.88),
    ('Squat', 0.6, 0.4, 1.08),
    ('Hinge', 0.2, 0.9, 0.9),
    ('Core', 1.05, 0.3, 1.06),
  ];

  static const _height = 170.0;

  double _level((String, double, double, double) bar, double t) {
    final stops = [
      (0.6, 0.1),
      (1.0, bar.$2),
      (1.5, bar.$3),
      (1.9, bar.$4),
      (2.2, 1.0),
    ];
    if (t <= stops.first.$1) return stops.first.$2;
    for (var i = 1; i < stops.length; i++) {
      final (from, a) = stops[i - 1];
      final (to, b) = stops[i];
      if (t < to) {
        return a + (b - a) * _along(t, from, to - from, Curves.easeInOut);
      }
    }
    return 1;
  }

  @override
  Widget build(BuildContext context) {
    return _SceneClock(
      seconds: 2.8,
      builder: (t) {
        final line = _along(t, 2.1, 0.35);
        return Center(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (index, bar) in _bars.indexed) ...[
                    if (index > 0) const SizedBox(width: 14),
                    SizedBox(
                      width: 46,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            height: _height,
                            child: OverflowBox(
                              alignment: Alignment.bottomCenter,
                              minHeight: 0,
                              maxHeight: _height * 1.2,
                              child: Container(
                                height: _height * _level(bar, t),
                                decoration: BoxDecoration(
                                  color: AppColors.accentPrimary,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            bar.$1,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.visible,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              Positioned(
                left: -10,
                right: -10,
                top: -1,
                child: Opacity(
                  opacity: line,
                  child: Transform.scale(
                    scaleX: line,
                    child: const SizedBox(
                      height: 2,
                      child: CustomPaint(painter: _DashPainter()),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DashPainter extends CustomPainter {
  const _DashPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = AppColors.green;
    for (var x = 0.0; x < size.width; x += 10) {
      canvas.drawRect(
        Rect.fromLTWH(x, 0, (size.width - x).clamp(0, 6), size.height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DashPainter oldDelegate) => false;
}

// ── 4. The starting level ───────────────────────────────────────────────────

/// The user's own wheel, building itself the way it does nowhere else in
/// the app: the hub, the branches, then the steps they start on.
class StartingLevelScene extends StatelessWidget {
  final List<WheelFamily> families;
  final Set<String> activeCategoryIds;
  final Set<String> lockedCategoryIds;

  const StartingLevelScene({
    super.key,
    required this.families,
    required this.activeCategoryIds,
    required this.lockedCategoryIds,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SizedBox(
        width: 292,
        child: SkillWheel(
          families: families,
          activeCategoryIds: activeCategoryIds,
          lockedCategoryIds: lockedCategoryIds,
          revealOnEntry: true,
        ),
      ),
    );
  }
}
