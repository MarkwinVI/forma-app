import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../../core/theme/app_colors.dart';
import '../../core/widgets/loading_indicator.dart';
import '../../core/widgets/polished.dart';
import '../../data/services/analytics_service.dart';
import '../progress/skill_wheel_bundle.dart';
import 'program_building_scenes.dart';
import 'program_decisions.dart';
import 'program_setup_steps.dart';

/// What the user watches while their program is saved: the four decisions
/// behind it, one at a time, each with its picture — and then the same
/// four, ticked off, with the headings turned into outcomes.
///
/// Every decision stays up long enough to read; a tap anywhere moves on
/// sooner. The last one draws the user's own skill wheel, so it waits for
/// the save to land ([saved]); without a wheel to draw it is passed over.
///
/// With Reduce Motion, or a screen reader running, there is nothing to
/// watch: the page waits for the save and goes straight to the summary.
class ProgramBuildingView extends StatefulWidget {
  final ProgramSetupResult result;

  /// Draws the split's figures as female, as Insights does.
  final bool female;

  /// Whether the program is written and [bundle] is final.
  final bool saved;

  /// The wheel the answers drew; null until [saved], and after it when the
  /// load failed.
  final SkillWheelBundle? bundle;

  /// Continue, on the summary.
  final VoidCallback onContinue;

  const ProgramBuildingView({
    super.key,
    required this.result,
    this.female = false,
    required this.saved,
    required this.bundle,
    required this.onContinue,
  });

  /// How long each decision is up: the longer ones have more to read, or
  /// more to watch.
  static const stepDurations = [
    Duration(milliseconds: 4000),
    Duration(milliseconds: 3400),
    Duration(milliseconds: 3200),
    Duration(milliseconds: 4600),
  ];

  @override
  State<ProgramBuildingView> createState() => _ProgramBuildingViewState();
}

class _ProgramBuildingViewState extends State<ProgramBuildingView>
    with TickerProviderStateMixin {
  late final List<ProgramDecision> _decisions = programDecisions(widget.result);

  /// How far the current decision is through its time.
  late final AnimationController _clock = AnimationController(vsync: this)
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed) _advance();
    });

  /// Breathes the finished segment while the save is still under way.
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  int _step = 0;

  /// Out of things to show until the save lands.
  bool _waiting = false;

  /// On the summary.
  bool _ready = false;

  /// Null until the settings can first be read.
  bool? _still;

  static const _titleStyle = TextStyle(
    fontSize: 34,
    fontWeight: FontWeight.w800,
    color: AppColors.textPrimary,
    letterSpacing: -0.92,
    height: 1.05,
  );

  @override
  void initState() {
    super.initState();
    AnalyticsService.screen('program_building');
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_still != null) return;
    _still = MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    if (!_still!) {
      _play();
    } else if (widget.saved) {
      _ready = true;
    }
  }

  @override
  void didUpdateWidget(covariant ProgramBuildingView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.saved || !widget.saved) return;
    if (_still!) {
      _finish();
    } else if (_waiting) {
      _advance();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    _pulse.dispose();
    super.dispose();
  }

  void _play() {
    _clock
      ..duration = ProgramBuildingView.stepDurations[_step]
      ..forward(from: 0);
  }

  bool get _hasWheel => widget.bundle?.families.isNotEmpty ?? false;

  /// On to the next decision — its time is up, or the user tapped.
  void _advance() {
    if (_ready || _still!) return;
    final wheelNext = _step == _decisions.length - 2;
    if (wheelNext && !widget.saved) {
      if (_waiting) return;
      _clock.stop();
      setState(() => _waiting = true);
      _pulse.repeat(reverse: true);
      return;
    }
    if (_step == _decisions.length - 1 || (wheelNext && !_hasWheel)) {
      _finish();
      return;
    }
    _pulse.stop();
    HapticFeedback.lightImpact();
    setState(() {
      _waiting = false;
      _step++;
    });
    _play();
  }

  void _finish() {
    _clock.stop();
    _pulse.stop();
    if (!_still!) HapticFeedback.lightImpact();
    AnalyticsService.screen('program_summary');
    setState(() {
      _waiting = false;
      _ready = true;
    });
  }

  Duration _time(int milliseconds) =>
      _still! ? Duration.zero : Duration(milliseconds: milliseconds);

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // The save is under way: there is no stepping back out of it.
      canPop: _ready,
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: _ready ? null : _advance,
          child: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 18),
                // The segments fold away at the end, and the title rises
                // into their place.
                AnimatedContainer(
                  duration: _time(450),
                  curve: Curves.easeOutCubic,
                  height: _ready || _still! ? 0 : 42,
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  alignment: Alignment.topCenter,
                  child: AnimatedOpacity(
                    duration: _time(200),
                    opacity: _ready || _still! ? 0 : 1,
                    child: ExcludeSemantics(child: _segments()),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  child: Semantics(
                    header: true,
                    liveRegion: true,
                    child: _swap(
                      duration: _time(400),
                      child: Text(
                        _ready
                            ? 'Your program is ready'
                            : 'Building your program',
                        key: ValueKey(_ready),
                        style: _titleStyle,
                        textScaler: _timedScaler(context),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: _time(450),
                    reverseDuration: _time(200),
                    switchInCurve:
                        const Interval(0.35, 1, curve: Curves.easeOutCubic),
                    layoutBuilder: (current, previous) => Stack(
                      fit: StackFit.expand,
                      children: [...previous, if (current != null) current],
                    ),
                    child: _ready
                        ? _summary()
                        : _still!
                            ? const Center(
                                key: ValueKey('waiting'),
                                child: LoadingIndicator(),
                              )
                            : LayoutBuilder(
                                key: const ValueKey('building'),
                                builder: _building,
                              ),
                  ),
                ),
                if (_ready)
                  _FadeIn(
                    duration: _time(500),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(22, 12, 22, 12),
                      child: PillButton(
                        label: 'Continue',
                        radius: 14,
                        onTap: widget.onContinue,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// One segment per decision, filling as its time passes.
  Widget _segments() {
    return AnimatedBuilder(
      animation: Listenable.merge([_clock, _pulse]),
      builder: (_, __) => Row(
        children: [
          for (var i = 0; i < _decisions.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: ColoredBox(
                  color: AppColors.surface3,
                  child: SizedBox(
                    height: 4,
                    child: FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: i < _step || (i == _step && _waiting)
                          ? 1
                          : i == _step
                              ? _clock.value
                              : 0,
                      child: ColoredBox(
                        color: AppColors.accentPrimary.withValues(
                          alpha: i == _step && _waiting
                              ? 1 - 0.55 * _pulse.value
                              : 1,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// The words on screen for only a few seconds grow with the text size up
  /// to where they still fit beside their picture. The summary says all of
  /// it again, at full size and for as long as it takes to read.
  TextScaler _timedScaler(BuildContext context) =>
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4);

  static const _padding = EdgeInsets.fromLTRB(22, 30, 22, 24);

  /// The height left for the scene once the words under it have theirs: a
  /// short screen shrinks the picture, never pushes the words off it.
  double _sceneHeight(
    BoxConstraints constraints,
    ProgramDecision decision,
    TextScaler scaler,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        style: DefaultTextStyle.of(context).style,
        children: [
          TextSpan(text: '${decision.working}\n', style: _workingStyle),
          TextSpan(text: decision.why, style: _whyStyle),
        ],
      ),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout(maxWidth: constraints.maxWidth - _padding.horizontal);
    final words = painter.height + 6 + 22;
    painter.dispose();
    return (constraints.maxHeight - _padding.vertical - words)
        .clamp(110.0, buildingSceneSize.height);
  }

  Widget _building(BuildContext context, BoxConstraints constraints) {
    final decision = _decisions[_step];
    final scaler = _timedScaler(context);
    return SingleChildScrollView(
      padding: _padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExcludeSemantics(
            child: IgnorePointer(
              child: _swap(
                slide: const Offset(60, 0),
                alignment: Alignment.center,
                child: SizedBox(
                  key: ValueKey('scene-$_step'),
                  height: _sceneHeight(constraints, decision, scaler),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    // Drawn to size like an illustration; the words that
                    // matter are under it, and those do scale.
                    child: MediaQuery.withNoTextScaling(
                      child: SizedBox.fromSize(
                        size: buildingSceneSize,
                        child: _scene(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 22),
          _swap(
            child: Column(
              key: ValueKey('words-$_step'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  decision.working,
                  style: _workingStyle,
                  textScaler: scaler,
                ),
                const SizedBox(height: 6),
                Text(decision.why, style: _whyStyle, textScaler: scaler),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _scene() {
    final bundle = widget.bundle;
    return switch (_step) {
      0 => SplitScene(split: widget.result.split, female: widget.female),
      1 => EquipmentScene(equipment: widget.result.equipment),
      2 => const BalanceScene(),
      _ => StartingLevelScene(
          families: bundle!.families,
          activeCategoryIds: bundle.activeCategoryIds,
          lockedCategoryIds: bundle.treeLocks.keys.toSet(),
        ),
    };
  }

  /// The four decisions again, as outcomes.
  Widget _summary() {
    return SingleChildScrollView(
      key: const ValueKey('summary'),
      padding: const EdgeInsets.fromLTRB(22, 34, 22, 24),
      child: Column(
        children: [
          for (final (index, decision) in _decisions.indexed) ...[
            if (index > 0) const SizedBox(height: 22),
            MergeSemantics(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: AppColors.greenSoft,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.check_rounded,
                      size: 17,
                      color: AppColors.green,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            decision.done,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.3,
                              height: 1.3,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(decision.why, style: _whyStyle),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  static const _workingStyle = TextStyle(
    fontSize: 26,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.4,
    height: 1.25,
    color: AppColors.textPrimary,
  );

  static const _whyStyle = TextStyle(
    fontSize: 15,
    height: 1.45,
    color: AppColors.textSecondary,
  );

  /// Swaps one keyed child for the next: the old one leaves the way it was
  /// heading while the new one follows it in.
  Widget _swap({
    required Widget child,
    Offset slide = const Offset(0, 14),
    AlignmentGeometry alignment = Alignment.topLeft,
    Duration duration = const Duration(milliseconds: 420),
  }) {
    return AnimatedSwitcher(
      duration: duration,
      reverseDuration: duration * 0.6,
      switchInCurve: const Interval(0.3, 1, curve: Curves.easeOutCubic),
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) => Stack(
        alignment: alignment,
        children: [...previous, if (current != null) current],
      ),
      transitionBuilder: (page, animation) {
        final from = page.key == child.key ? slide : -slide;
        return FadeTransition(
          opacity: animation,
          child: AnimatedBuilder(
            animation: animation,
            builder: (_, moving) => Transform.translate(
              offset: from * (1 - animation.value),
              child: moving,
            ),
            child: page,
          ),
        );
      },
      child: child,
    );
  }
}

/// Fades its child in once, on arrival.
class _FadeIn extends StatelessWidget {
  final Duration duration;
  final Widget child;

  const _FadeIn({required this.duration, required this.child});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (_, opacity, child) => Opacity(opacity: opacity, child: child),
      child: child,
    );
  }
}
