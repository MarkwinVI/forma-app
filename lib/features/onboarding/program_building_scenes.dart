import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/theme/app_colors.dart';
import '../../data/models/equipment_model.dart';
import '../../data/models/training_program_model.dart';
import '../progress/widgets/skill_wheel.dart';

/// The pictures on the loading screen that ends setup, one per decision:
/// the splits compared and one picked, the equipment kept and the rest
/// falling away, the five movement patterns levelling out, and the user's
/// own skill wheel building itself.
///
/// Each plays once from the moment it appears and then holds its last
/// frame. They are decoration: the words beside them say the same thing,
/// so the host leaves them out of semantics.

/// The room every scene is given; the scenes draw at this size and scale
/// down together on a screen too narrow for it.
const buildingSceneSize = Size(320, 300);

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

/// The three splits, each a pair of bodies with what its workouts train in
/// blue. The highlight passes over all three and settles on [split].
class SplitScene extends StatelessWidget {
  final TrainingProgramType split;

  /// The female figures instead of the male ones, as on Insights.
  final bool female;

  const SplitScene({super.key, required this.split, this.female = false});

  static const _landsAt = 2.1;

  static const _options = [
    (TrainingProgramType.fullBody, 'Full body', 'full_front', 'full_back'),
    (TrainingProgramType.pushPull, 'Push / pull', 'push', 'pull'),
    (TrainingProgramType.upperLower, 'Upper / lower', 'upper', 'lower'),
  ];

  /// How lit option [index] is at [t]: the passing highlight, or the one
  /// that stays.
  double _lit(int index, bool chosen, double t) {
    final passes = 0.75 + index * 0.45;
    final passing = _along(t, passes, 0.1, Curves.linear) -
        _along(t, passes + 0.4, 0.1, Curves.linear);
    return chosen && t >= _landsAt
        ? _along(t, _landsAt, 0.15, Curves.linear)
        : passing;
  }

  @override
  Widget build(BuildContext context) {
    return _SceneClock(
      seconds: 3,
      builder: (t) => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (final (index, option) in _options.indexed) ...[
            if (index > 0) const SizedBox(height: 10),
            _card(option, index, t),
          ],
        ],
      ),
    );
  }

  Widget _card(
    (TrainingProgramType, String, String, String) option,
    int index,
    double t,
  ) {
    final (type, name, first, second) = option;
    final chosen = type == split;
    final lit = _lit(index, chosen, t);
    final fade = chosen ? 0.0 : _along(t, _landsAt, 0.35);
    final bump = chosen
        ? _along(t, _landsAt, 0.15) - _along(t, _landsAt + 0.15, 0.3)
        : 0.0;

    Widget figure(String name) => SvgPicture.asset(
          'assets/splits/${female ? 'female' : 'male'}_$name.svg',
          width: 43,
          height: 74,
        );

    return Opacity(
      opacity: 1 - 0.6 * fade,
      child: Transform.scale(
        scale: 1 + 0.05 * bump,
        child: Container(
          width: 320,
          height: 90,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: Color.lerp(
              AppColors.surface,
              Color.alphaBlend(AppColors.accentSoft, AppColors.surface),
              lit,
            ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              width: 2,
              color: Color.lerp(
                Colors.white.withValues(alpha: 0.08),
                AppColors.accentPrimary,
                lit,
              )!,
            ),
          ),
          child: Row(
            children: [
              figure(first),
              const SizedBox(width: 8),
              figure(second),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              if (chosen) _Tick(size: 28, t: t, at: _landsAt + 0.15),
            ],
          ),
        ),
      ),
    );
  }
}

// ── 2. The equipment ────────────────────────────────────────────────────────

/// One tile of the equipment scene: something to train with, and whether
/// the user has it.
class EquipmentTile {
  final String label;

  /// Stroke paths on a 24-unit grid.
  final String icon;
  final bool kept;

  const EquipmentTile(this.label, this.icon, {required this.kept});
}

const _bodyweightIcon = 'M14 4.5a2 2 0 1 1-4 0a2 2 0 1 1 4 0'
    'M12 8v7M6 10h12M12 15l-3.5 6M12 15l3.5 6';
const _machinesIcon = 'M5 21V3h14v18M5 21h14M9 11h6M9 14h6M9 17h6M12 3v8';

String _iconFor(EquipmentItem item) => switch (item) {
      EquipmentItem.pullUpBar => 'M3 5h18M6 5v15M18 5v15',
      EquipmentItem.dipBars => 'M4 8h6M14 8h6M7 8v12M17 8v12M4 20h6M14 20h6',
      EquipmentItem.barbell => 'M2 12h20M6 7v10M9 9v6M18 7v10M15 9v6',
      EquipmentItem.dumbbells =>
        'M9 12h6M6.5 8v8M9 9v6M17.5 8v8M15 9v6M4 10.5v3M20 10.5v3',
      EquipmentItem.kettlebell =>
        'M8.3 10.3L9 4.5h6l.7 5.8M18 15a6 6 0 1 1-12 0a6 6 0 1 1 12 0',
      EquipmentItem.rings =>
        'M7 3v8M17 3v8M10.5 14.5a3.5 3.5 0 1 1-7 0a3.5 3.5 0 1 1 7 0'
            'M20.5 14.5a3.5 3.5 0 1 1-7 0a3.5 3.5 0 1 1 7 0',
      EquipmentItem.parallettes => 'M3 9h18M6 9v9M18 9v9M3.5 18h5M15.5 18h5',
      EquipmentItem.bands => 'M12 3c3 0 4 4 4 9s-1 9-4 9-4-4-4-9 1-9 4-9z',
      EquipmentItem.weightVest =>
        'M8 3v3a4 4 0 0 0 8 0V3M8 3H5v18h14V3h-3M8.5 13h7M8.5 16.5h7',
    };

/// The four tiles for an answer: what the user trains with, then — while
/// there is room — the gym kit the program does without. Bodyweight stands
/// in where they have nothing, or one thing, so something is always kept.
List<EquipmentTile> equipmentTiles(EquipmentAnswer equipment) {
  EquipmentTile tile(EquipmentItem item, {required bool kept}) => EquipmentTile(
        item == EquipmentItem.bands ? 'Bands' : item.label,
        _iconFor(item),
        kept: kept,
      );
  const machines = EquipmentTile('Machines', _machinesIcon, kept: true);

  if (equipment.kind == SetupEquipment.fullGym) {
    return [
      tile(EquipmentItem.pullUpBar, kept: true),
      tile(EquipmentItem.dipBars, kept: true),
      tile(EquipmentItem.barbell, kept: true),
      machines,
    ];
  }

  final owned = equipment.isSome ? equipment.items : const <EquipmentItem>{};
  return [
    for (final item in owned) tile(item, kept: true),
    if (owned.length < 2)
      const EquipmentTile('Bodyweight', _bodyweightIcon, kept: true),
    if (!owned.contains(EquipmentItem.barbell))
      tile(EquipmentItem.barbell, kept: false),
    const EquipmentTile('Machines', _machinesIcon, kept: false),
    if (!owned.contains(EquipmentItem.dumbbells))
      tile(EquipmentItem.dumbbells, kept: false),
    if (!owned.contains(EquipmentItem.kettlebell))
      tile(EquipmentItem.kettlebell, kept: false),
  ].take(4).toList();
}

/// What the user has gets its check; what they do not falls off the page.
class EquipmentScene extends StatelessWidget {
  final EquipmentAnswer equipment;

  const EquipmentScene({super.key, required this.equipment});

  static const _leave = Cubic(0.6, -0.3, 0.8, 0.5);

  @override
  Widget build(BuildContext context) {
    final tiles = equipmentTiles(equipment);
    return ClipRect(
      child: _SceneClock(
        seconds: 3.4,
        builder: (t) {
          var keptBefore = 0, goneBefore = 0;
          final children = <Widget>[
            for (final tile in tiles)
              tile.kept
                  ? _tile(tile, t, at: 0.9 + 0.4 * keptBefore++)
                  : _falling(tile, t, goneBefore++),
          ];
          return Center(
            child: SizedBox(
              width: 290,
              child: Wrap(spacing: 14, runSpacing: 14, children: children),
            ),
          );
        },
      ),
    );
  }

  Widget _falling(EquipmentTile tile, double t, int order) {
    final gone = _along(t, 1.65 + order * 0.35, 0.7, _leave);
    return Opacity(
      opacity: (1 - gone).clamp(0.0, 1.0),
      child: Transform.translate(
        offset: Offset(0, 150 * gone),
        child: Transform.rotate(
          angle: (order.isEven ? -0.24 : 0.24) * gone,
          child: _tile(tile, t),
        ),
      ),
    );
  }

  Widget _tile(EquipmentTile tile, double t, {double? at}) {
    return Container(
      width: 138,
      height: 118,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Stack(
        children: [
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SvgPicture.string(
                  '<svg viewBox="0 0 24 24" fill="none" stroke="#F7F7F8" '
                  'stroke-width="1.8" stroke-linecap="round" '
                  'stroke-linejoin="round"><path d="${tile.icon}"/></svg>',
                  width: 34,
                  height: 34,
                ),
                const SizedBox(height: 10),
                Text(
                  tile.label,
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          if (at != null)
            Positioned(
              right: 10,
              top: 10,
              child: _Tick(size: 24, t: t, at: at),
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
