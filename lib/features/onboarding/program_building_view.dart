import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../../core/theme/app_colors.dart';
import '../../core/widgets/loading_indicator.dart';
import '../../core/widgets/polished.dart';
import '../../core/widgets/type_led.dart';
import '../../data/services/analytics_service.dart';
import '../progress/skill_wheel_bundle.dart';
import 'program_building_scenes.dart';
import 'program_decisions.dart';
import 'program_setup_steps.dart';

/// What the user watches while their program is saved: the four decisions
/// behind it, one at a time, each the page's title with its picture under
/// it — and then the whole program said once, in two sentences.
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
                // The segments fold away at the end.
                AnimatedContainer(
                  duration: _time(450),
                  curve: Curves.easeOutCubic,
                  height: _ready || _still! ? 0 : 30,
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  alignment: Alignment.topCenter,
                  child: AnimatedOpacity(
                    duration: _time(200),
                    opacity: _ready || _still! ? 0 : 1,
                    child: ExcludeSemantics(child: _segments()),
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
                            ? Padding(
                                key: const ValueKey('waiting'),
                                padding:
                                    const EdgeInsets.fromLTRB(22, 24, 22, 0),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Semantics(
                                      header: true,
                                      liveRegion: true,
                                      child: const Text(
                                        'Building your program',
                                        style: _titleStyle,
                                      ),
                                    ),
                                    const Expanded(
                                      child: Center(child: LoadingIndicator()),
                                    ),
                                  ],
                                ),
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
  /// to where they still fit above their picture.
  TextScaler _timedScaler(BuildContext context) =>
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4);

  static const _padding = EdgeInsets.fromLTRB(22, 0, 22, 24);
  static const _eyebrowGap = 10.0;
  static const _sceneGap = 26.0;

  /// The height left for the scene once the words above it have theirs: a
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
          TextSpan(text: 'BUILDING YOUR PROGRAM\n', style: _eyebrowStyle),
          TextSpan(text: '${decision.working}\n', style: _titleStyle),
          TextSpan(text: decision.why, style: _whyStyle),
        ],
      ),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout(maxWidth: constraints.maxWidth - _padding.horizontal);
    final words = painter.height + _eyebrowGap + 10 + _sceneGap;
    painter.dispose();
    return (constraints.maxHeight - _padding.vertical - words)
        .clamp(110.0, double.infinity);
  }

  /// One decision: what is being built as a small label, the decision as
  /// the page's title with its reason, and the picture in what is left.
  Widget _building(BuildContext context, BoxConstraints constraints) {
    final decision = _decisions[_step];
    final scaler = _timedScaler(context);
    return SingleChildScrollView(
      padding: _padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'BUILDING YOUR PROGRAM',
            style: _eyebrowStyle,
            textScaler: scaler,
          ),
          const SizedBox(height: _eyebrowGap),
          _swap(
            child: Column(
              key: ValueKey('words-$_step'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  liveRegion: true,
                  child: Text(
                    decision.working,
                    style: _titleStyle,
                    textScaler: scaler,
                  ),
                ),
                const SizedBox(height: 10),
                Text(decision.why, style: _whyStyle, textScaler: scaler),
              ],
            ),
          ),
          const SizedBox(height: _sceneGap),
          ExcludeSemantics(
            child: IgnorePointer(
              child: _swap(
                slide: const Offset(60, 0),
                alignment: Alignment.center,
                child: SizedBox(
                  key: ValueKey('scene-$_step'),
                  height: _sceneHeight(constraints, decision, scaler),
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      // Drawn to size like an illustration; the words that
                      // matter are above it, and those do scale.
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

  /// The program in one message: what the user told us and what came of
  /// it, with their own answers as the bright words.
  Widget _summary() {
    final result = widget.result;
    return SingleChildScrollView(
      key: const ValueKey('summary'),
      padding: const EdgeInsets.fromLTRB(26, 34, 26, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 52,
            height: 52,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: AppColors.greenSoft,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.check_rounded,
              size: 30,
              color: AppColors.green,
            ),
          ),
          const SizedBox(height: 26),
          Semantics(
            header: true,
            liveRegion: true,
            child: const Text('Your program is ready', style: _titleStyle),
          ),
          for (final (index, sentence) in programMessage(result).indexed) ...[
            SizedBox(height: index == 0 ? 26 : 18),
            Text.rich(
              TextSpan(
                children: [
                  for (final part in sentence)
                    TextSpan(
                      text: part.text,
                      style: part.bright ? _brightStyle : null,
                    ),
                ],
              ),
              style: _messageStyle,
            ),
          ],
          if (needsABar(result.equipment)) ...[
            const SizedBox(height: 18),
            const Text(
              'You will need a bar for pull-ups and rows.',
              style: _whyStyle,
            ),
          ],
          const SizedBox(height: 22),
          const Text(
            'Built on proven training principles.',
            style: TextStyle(
              fontSize: 14.5,
              height: 1.45,
              color: AppColors.textMuted,
            ),
          ),
        ],
      ),
    );
  }

  static final _eyebrowStyle = monoStyle();

  static const _messageStyle = TextStyle(
    fontSize: 23,
    fontWeight: FontWeight.w500,
    letterSpacing: -0.4,
    height: 1.38,
    color: AppColors.textMuted,
  );

  static const _brightStyle = TextStyle(
    fontWeight: FontWeight.w700,
    color: AppColors.textPrimary,
  );

  static const _whyStyle = TextStyle(
    fontSize: 15.5,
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
