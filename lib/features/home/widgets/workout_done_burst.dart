import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';

/// The finished session's celebration: a check that pops in over a soft
/// green glow, rings expanding out from it and sparks twinkling around.
/// It is drawn at one size and fitted to whatever box it is given, so the
/// card it sits in decides how big it is.
///
/// Under Reduce Motion it holds a still frame — the check landed, the rings
/// and sparks mid-cycle — so it still reads as a burst.
class WorkoutDoneBurst extends StatefulWidget {
  const WorkoutDoneBurst({super.key});

  @override
  State<WorkoutDoneBurst> createState() => _WorkoutDoneBurstState();
}

class _WorkoutDoneBurstState extends State<WorkoutDoneBurst>
    with TickerProviderStateMixin {
  late final AnimationController _pop;
  late final AnimationController _rings;
  late final AnimationController _sparks;

  /// Whether the perpetual parts of the burst are running.
  bool _looping = false;

  @override
  void initState() {
    super.initState();
    _pop = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _rings = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3400),
    );
    _sparks = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4000),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      _pop.value = 1;
      _rings.stop();
      _sparks.stop();
      _rings.value = 0.35;
      _sparks.value = 0.5;
      _looping = false;
    } else if (!_looping) {
      _looping = true;
      if (!_pop.isCompleted) _pop.forward();
      _rings.repeat();
      _sparks.repeat();
    }
  }

  @override
  void dispose() {
    _pop.dispose();
    _rings.dispose();
    _sparks.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: Listenable.merge([_pop, _rings, _sparks]),
        builder: (context, _) => FittedBox(
          fit: BoxFit.contain,
          child: SizedBox(
            width: 300,
            height: 260,
            child: _Burst(
              pop: _pop.value,
              rings: _rings.value,
              sparks: _sparks.value,
            ),
          ),
        ),
      ),
    );
  }
}

/// One frame of the celebration. All phases come from the parent's
/// controllers.
class _Burst extends StatelessWidget {
  // (fractional x, fractional y, diameter, color, phase 0-1)
  static final _sparks = <(double, double, double, Color, double)>[
    (0.189, 0.414, 4, AppColors.accentPrimary, 0.00),
    (0.323, 0.228, 3, _light, 0.15),
    (0.498, 0.152, 5, AppColors.green, 0.30),
    (0.706, 0.248, 3, AppColors.accentPrimary, 0.075),
    (0.821, 0.448, 4, _light, 0.40),
    (0.139, 0.690, 3, AppColors.green, 0.225),
    (0.861, 0.724, 3, AppColors.accentPrimary, 0.50),
    (0.274, 0.869, 4, _light, 0.35),
    (0.726, 0.890, 4, AppColors.green, 0.125),
  ];
  static const _light = Color(0xFFDDE3FF);

  final double pop;
  final double rings;
  final double sparks;

  const _Burst({required this.pop, required this.rings, required this.sparks});

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        // Soft green glow, transparent well before the edges. A tint of the
        // green rather than a fixed dark one, so it sits on the card's
        // surface as it would on the page.
        Container(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              radius: 0.46,
              colors: [
                AppColors.green.withValues(alpha: 0.10),
                AppColors.green.withValues(alpha: 0),
              ],
            ),
          ),
        ),
        // Expanding ring pulses.
        for (var i = 0; i < 3; i++) _ring((rings + i / 3) % 1),
        // Twinkling sparks.
        for (final s in _sparks) _spark(s),
        // Popping check badge.
        Transform.scale(
          scale: Curves.easeOutBack.transform(pop.clamp(0.0, 1.0)),
          child: Opacity(
            opacity: (pop * 2).clamp(0.0, 1.0),
            child: Container(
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
              child: const Icon(
                Icons.check_rounded,
                size: 44,
                color: AppColors.green,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _ring(double phase) {
    final scale = 0.5 + phase;
    final opacity = (0.5 * (1 - phase)).clamp(0.0, 1.0);
    return Opacity(
      opacity: opacity,
      child: Transform.scale(
        scale: scale,
        child: Container(
          width: 150,
          height: 150,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: AppColors.green.withValues(alpha: 0.45),
              width: 1.5,
            ),
          ),
        ),
      ),
    );
  }

  Widget _spark((double, double, double, Color, double) s) {
    final (fx, fy, size, color, phase) = s;
    final local = (sparks + phase) % 1;
    final tri = 1 - (2 * local - 1).abs(); // 0 → 1 → 0
    final opacity = (0.15 + 0.8 * tri).clamp(0.0, 1.0);
    final dy = -8.0 * tri;
    return Align(
      alignment: Alignment(fx * 2 - 1, fy * 2 - 1),
      child: Transform.translate(
        offset: Offset(0, dy),
        child: Opacity(
          opacity: opacity,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(shape: BoxShape.circle, color: color),
          ),
        ),
      ),
    );
  }
}
