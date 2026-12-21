import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show debugPrint, listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../../core/theme/app_colors.dart';
import '../../core/widgets/polished.dart';
import '../../core/widgets/skill_tree_map.dart';
import '../../data/catalog/exercise_catalog.dart';
import '../../data/catalog/skill_category_catalog.dart';
import '../../data/models/exercise_model.dart';
import '../../data/models/onboarding_profile_model.dart';
import '../../data/services/analytics_service.dart';
import '../../data/services/auth_service.dart';
import '../../data/services/membership_service.dart';
import '../../data/services/meta_ads_service.dart';
import '../home/program_ready_view.dart';
import '../progress/skill_wheel_bundle.dart';
import 'program_building_view.dart';
import 'program_setup_steps.dart';

/// Post-signup onboarding, one flow from the pitch to a built program: what
/// drew them here → three grounded beats (the skill tree route, the workout
/// that levels up, the data loop that eases you back) → archetype radar →
/// about you → the tracking
/// ask (iOS, once, for the ad campaigns) → the program
/// questions (schedule, equipment, bodyweight, starting strength) → the
/// decisions behind the program, shown while it is saved → the map the
/// answers drew, and the membership choice. Everything is written when
/// the program is built: the profile to `user_onboarding_profiles`, the
/// program through the host's save.

// ── Shared type styles ──────────────────────────────────────────────────────

TextStyle _mono({
  required Color color,
  double size = 10.5,
  double spacing = 1.5,
  FontWeight weight = FontWeight.w700,
}) =>
    TextStyle(
      fontFamily: 'RobotoMono',
      fontSize: size,
      fontWeight: weight,
      letterSpacing: spacing,
      color: color,
    );

const _titleStyle = TextStyle(
  fontSize: 26,
  fontWeight: FontWeight.w700,
  letterSpacing: -0.6,
  height: 1.12,
  color: AppColors.textPrimary,
);

const _captionStyle = TextStyle(
  fontSize: 14,
  height: 1.5,
  color: AppColors.textSecondary,
);

// ── Archetype radar data ────────────────────────────────────────────────────

class _Archetype {
  final String id;
  final double dir; // degrees on the radar; -90 is up
  final String name;
  final String sub;
  final Color hue;

  const _Archetype(this.id, this.dir, this.name, this.sub, this.hue);
}

const _archetypes = [
  _Archetype(
      'technician',
      -90,
      'The Technician',
      'More time on skill progressions and getting your form right.',
      Color(0xFFA78BFA)),
  _Archetype(
      'specialist',
      -45,
      'The Specialist',
      'Leans on static holds like the planche and front lever.',
      Color(0xFF7FA8F0)),
  _Archetype(
      'powerhouse',
      0,
      'The Powerhouse',
      'Low reps and added weight to build raw strength.',
      AppColors.accentPrimary),
  _Archetype(
      'heavyweight',
      45,
      'The Heavyweight',
      'Heavy lifting for strength, with extra sets to add size.',
      Color(0xFF7DB0FF)),
  _Archetype('builder', 90, 'The Builder',
      'Higher reps and more volume to put on muscle.', Color(0xFFF472B6)),
  _Archetype(
      'natural',
      135,
      'The Natural',
      'Steady strength work with enough mobility to move well.',
      Color(0xFF7EC8D6)),
  _Archetype(
      'mover',
      180,
      'The Mover',
      'More mobility work so you move well and stay injury-free.',
      Color(0xFF4ECDC4)),
  _Archetype(
      'artist',
      225,
      'The Artist',
      'Handstand and balance work, with the flexibility to match.',
      Color(0xFF7FB8E6)),
];

const _balancedArchetype = _Archetype('generalist', -90, 'The Generalist',
    'A bit of everything, without specializing.', AppColors.accentPrimary);

class _RadarAxis {
  final String label;
  final double deg;
  final Color hue;

  const _RadarAxis(this.label, this.deg, this.hue);
}

const _radarAxes = [
  _RadarAxis('SKILLS', -90, Color(0xFFA78BFA)),
  _RadarAxis('STRENGTH', 0, AppColors.accentPrimary),
  _RadarAxis('PHYSIQUE', 90, Color(0xFFF472B6)),
  _RadarAxis('MOBILITY', 180, Color(0xFF4ECDC4)),
];

/// Absolute angular distance normalised to 0–180°.
double _angularDistance(double degrees) {
  final wrapped = ((degrees + 180) % 360 + 360) % 360;
  return (wrapped - 180).abs();
}

int _nearestArchetypeIndex(double angleDeg) {
  var best = 0;
  for (var i = 1; i < _archetypes.length; i++) {
    if (_angularDistance(_archetypes[i].dir - angleDeg) <
        _angularDistance(_archetypes[best].dir - angleDeg)) {
      best = i;
    }
  }
  return best;
}

// ── About-you choices ───────────────────────────────────────────────────────

class _Choice {
  final String id;
  final String label;
  final int flex; // relative width ×10

  const _Choice(this.id, this.label, {this.flex = 10});
}

/// The answers to "What drew you to Forma?", in the order shown. The ids
/// are what the profile stores and analytics segments by.
const _whyOtherId = 'other';
const _whyOptions = [
  _Choice('start_calisthenics', 'I want to start calisthenics'),
  _Choice('track_progress', 'I want to track and visualise my progress'),
  _Choice(
    'unstuck',
    'I’ve stopped making progress and want to get unstuck',
  ),
  _Choice('specific_skill', 'I want to learn a specific skill'),
  _Choice('clear_program', 'I want a clear workout program to follow'),
  _Choice('stay_consistent', 'I want help staying consistent with training'),
  _Choice('exploring', 'I’m just exploring'),
  _Choice(_whyOtherId, 'Other'),
];

const _freqChoices = [
  _Choice('0', 'I don’t train', flex: 20),
  _Choice('1-2', '1–2'),
  _Choice('3-4', '3–4'),
  _Choice('5+', '5+'),
];

const _genderChoices = [
  _Choice('f', 'Female'),
  _Choice('m', 'Male'),
  _Choice('na', 'Rather not say', flex: 16),
];

// ── Flow ────────────────────────────────────────────────────────────────────

/// The steps of the flow, in order. The last four ask the program
/// questions.
enum _Step {
  why('onboarding_why'),
  skills('onboarding_skills'),
  workout('onboarding_workout'),
  data('onboarding_data'),
  radar('onboarding_radar'),
  aboutYou('onboarding_about_you'),
  tracking('onboarding_tracking'),
  schedule('onboarding_schedule', ProgramSetupQuestion.schedule),
  equipment('onboarding_equipment', ProgramSetupQuestion.equipment),
  bodyweight('onboarding_bodyweight', ProgramSetupQuestion.bodyweight),
  strength('onboarding_strength', ProgramSetupQuestion.strength);

  /// The `$screen` name the step reports.
  final String screenName;

  /// The program question the step asks, when it is one.
  final ProgramSetupQuestion? question;

  const _Step(this.screenName, [this.question]);

  /// The intro beats only show something; every other step asks for an
  /// answer.
  bool get asksNothing =>
      this == _Step.skills || this == _Step.workout || this == _Step.data;
}

const _programIcons = {
  ProgramSetupQuestion.schedule: Icons.calendar_today_rounded,
  ProgramSetupQuestion.equipment: Icons.fitness_center_rounded,
  ProgramSetupQuestion.bodyweight: Icons.monitor_weight_rounded,
  ProgramSetupQuestion.strength: Icons.trending_up_rounded,
};

class OnboardingView extends StatefulWidget {
  final String userId;

  /// Whether to run the steps that end in the onboarding profile. Off when
  /// the answers are already on file — an older account, or a dev reset —
  /// and only the program is missing.
  final bool askProfile;

  /// Whether to run the program questions. Off for an older account that
  /// has a program but never answered onboarding: its program stays as it
  /// is, and the flow ends at the profile.
  final bool askProgram;

  /// Whether to ask for tracking permission on the way: iOS, and the
  /// system has never asked for this app (see
  /// [MetaAdsService.shouldAskTracking]). The step shows once, whatever
  /// the answer.
  final bool askTracking;

  /// Writes what the flow collected — the onboarding profile and the
  /// program, each null when it was not asked.
  final Future<void> Function(
    OnboardingProfileModel? profile,
    ProgramSetupResult? program,
  ) onSave;

  /// Leaves the flow: from the ready screen when a program was built,
  /// straight after the save when it was not.
  final VoidCallback onFinished;

  const OnboardingView({
    super.key,
    required this.userId,
    this.askProfile = true,
    this.askProgram = true,
    this.askTracking = false,
    required this.onSave,
    required this.onFinished,
  }) : assert(askProfile || askProgram);

  @override
  State<OnboardingView> createState() => _OnboardingViewState();
}

class _OnboardingViewState extends State<OnboardingView> {
  late final List<_Step> _steps = [
    for (final step in _Step.values)
      if (step == _Step.tracking
          ? widget.askTracking
          : step.question == null
              ? widget.askProfile
              : widget.askProgram)
        step,
  ];

  final _setup = ProgramSetupController();

  int _index = 0;
  int _dir = 1;
  bool _balanced = true;
  double _angleDeg = -90;
  int _age = 28;
  String? _gender;
  String? _freq;

  /// What drew them to Forma — any of [_whyOptions] — and, for 'other',
  /// their own words.
  final _why = <String>{};
  final _whyOther = TextEditingController();
  final _whyOtherFocus = FocusNode();

  /// The end of the why page's list — the field and the room under it —
  /// which the keyboard must not cover. The same nudge the support screens
  /// make: the keyboard rises over a few frames, and each one it takes
  /// more of the screen, the end is scrolled back above the pinned button.
  final _whyEndKey = GlobalKey();
  double _keyboardInset = 0;

  bool _saving = false;

  /// While the system tracking dialog is up, so a second tap cannot ask
  /// again.
  bool _askingTracking = false;

  /// The answers being built into a program, while the loading screen — and
  /// the summary it ends on — is up. Null before, and again when the save
  /// fails and the flow returns to the last question.
  ProgramSetupResult? _building;

  /// Everything is written and [_readyBundle] is final.
  bool _saved = false;

  /// Past the summary: the flow ends on the map the answers drew and the
  /// membership choice.
  bool _ready = false;

  /// The map for the loading screen's last scene and the ready screen. It
  /// stays null when the load failed.
  SkillWheelBundle? _readyBundle;

  _Step get _step => _steps[_index];

  _Archetype get _archetype => _balanced
      ? _balancedArchetype
      : _archetypes[_nearestArchetypeIndex(_angleDeg)];

  Color get _hue =>
      _step == _Step.radar ? _archetype.hue : AppColors.accentPrimary;

  bool get _isLast => _index == _steps.length - 1;

  /// The dip tip takes the equipment question's place in the flow, so the
  /// page slides to it like a step of its own.
  int get _viewKey => _index * 2 + (_setup.showingDipTip ? 1 : 0);

  @override
  void initState() {
    super.initState();
    _setup.addListener(_onSetupChanged);
    AnalyticsService.screen(_step.screenName);
  }

  @override
  void dispose() {
    _setup.dispose();
    _whyOther.dispose();
    _whyOtherFocus.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    if (inset == _keyboardInset) return;
    final rising = inset > _keyboardInset;
    _keyboardInset = inset;
    if (rising && _whyOtherFocus.hasFocus) _revealWhyEnd();
  }

  void _revealWhyEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final end = _whyEndKey.currentContext;
      if (!mounted || end == null) return;
      Scrollable.ensureVisible(
        end,
        alignment: 1,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  void _onSetupChanged() {
    if (mounted) setState(() {});
  }

  void _go(int next) {
    if (next < 0 || next >= _steps.length || next == _index) return;
    final leaving = _step.question;
    AnalyticsService.screen(_steps[next].screenName);
    setState(() {
      _dir = next > _index ? 1 : -1;
      _index = next;
    });
    // After the page has changed: what leaving tidies up (the bodyweight
    // keypad closing) must not redraw the page that is still fading out.
    if (leaving != null) _setup.depart(leaving);
    final arriving = _step.question;
    if (arriving != null) _setup.arrive(arriving);
  }

  void _advance() {
    if (_step == _Step.tracking) {
      _askTracking();
      return;
    }
    final question = _step.question;
    if (question != null && _setup.continueFrom(question)) {
      setState(() => _dir = 1);
      return;
    }
    if (_isLast) {
      _finish();
    } else {
      _go(_index + 1);
    }
  }

  /// The system tracking dialog, then onward whatever the answer — the
  /// page only ever shows once, and nothing in the flow depends on it.
  Future<void> _askTracking() async {
    if (_askingTracking) return;
    setState(() => _askingTracking = true);
    await MetaAdsService.instance.requestTracking();
    if (!mounted) return;
    setState(() => _askingTracking = false);
    _go(_index + 1);
  }

  void _back() {
    final question = _step.question;
    if (question != null && _setup.backFrom(question)) {
      setState(() => _dir = -1);
      return;
    }
    _go(_index - 1);
  }

  Future<void> _finish() async {
    if (_saving) return;

    final program = widget.askProgram ? _setup.result() : null;
    setState(() {
      _saving = true;
      _building = program;
    });
    try {
      await widget.onSave(
        !widget.askProfile
            ? null
            : OnboardingProfileModel(
                userId: widget.userId,
                archetype: _archetype.id,
                radarBalanced: _balanced,
                radarAngleDeg: _balanced ? null : _angleDeg,
                age: _age,
                gender: _gender,
                trainingFrequency: _freq,
                // In the order shown, whatever order they were picked in.
                motivations: [
                  for (final option in _whyOptions)
                    if (_why.contains(option.id)) option.id,
                ],
                motivationOther: _why.contains(_whyOtherId) &&
                        _whyOther.text.trim().isNotEmpty
                    ? _whyOther.text.trim()
                    : null,
                completedAt: DateTime.now().toUtc(),
              ),
        program,
      );
      if (!widget.askProgram) {
        widget.onFinished();
        return;
      }
      final bundle = await _loadReadyBundle();
      if (!mounted) return;
      setState(() {
        _saved = true;
        _readyBundle = bundle;
      });
    } catch (error, stackTrace) {
      debugPrint('Onboarding save failed: $error\n$stackTrace');
      if (!mounted) return;
      setState(() => _building = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            "Couldn't save your ${widget.askProgram ? 'program' : 'profile'}. "
            'Check your connection and try again.',
          ),
          action: SnackBarAction(label: 'Retry', onPressed: _finish),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// The wheel data the save started warming the moment it wrote the
  /// program — the Progress tab takes that warm-up later, so this only
  /// looks at it. A load that fails costs the map, not the screen.
  Future<SkillWheelBundle?> _loadReadyBundle() async {
    try {
      var future = peekWarmSkillWheelBundle()?.future;
      if (future == null) {
        final userId = AuthService().currentUser?.id;
        if (userId == null) return null;
        future = loadSkillWheelBundle(userId);
      }
      return await future;
    } catch (error, stackTrace) {
      debugPrint('Failed to load the program map: $error\n$stackTrace');
      return null;
    }
  }

  /// "Got it" where the step only shows something, "Continue" where it asks.
  /// Gender and training frequency both need an answer — "Rather not say"
  /// and "I don't train" are answers. Age always has one: the slider.
  bool get _profileAnswered => _gender != null && _freq != null;

  /// The profile step keeps "Continue" while it waits, greyed out (see
  /// [_canContinue]); a program question says what it is waiting for.
  String get _cta {
    if (_step.asksNothing) return 'Got it';
    if (_step == _Step.tracking) return 'Continue';
    final question = _step.question;
    if (question == null) return _isLast && _saving ? 'Saving…' : 'Continue';
    if (_setup.showingDipTip) return 'Got it';
    if (!_setup.answered(question)) return _setup.holdLabel(question);
    if (_isLast) return 'Build program';
    return 'Continue';
  }

  bool get _canContinue {
    if (_saving || _askingTracking) return false;
    // An option picked is enough; the words behind "Other" are optional.
    if (_step == _Step.why) return _why.isNotEmpty;
    if (_step == _Step.aboutYou) return _profileAnswered;
    final question = _step.question;
    return question == null || _setup.answered(question);
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) {
      // The map the answers drew, and the choice that gates the app. Both
      // the trial landing and "Not now" leave the flow the same way.
      return ProgramReadyView(
        service: MembershipService.instance,
        bundle: _readyBundle,
        onDone: widget.onFinished,
      );
    }
    final building = _building;
    if (building != null) {
      return ProgramBuildingView(
        result: building,
        female: _gender == 'f',
        saved: _saved,
        bundle: _readyBundle,
        onContinue: () => setState(() => _ready = true),
      );
    }

    final viewKey = _viewKey;
    return PopScope(
      // The back gesture steps backwards through the flow; on the first
      // step it leaves the app, as it would on any first screen.
      canPop: _index == 0 && !_setup.showingDipTip,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: SafeArea(
          child: Column(
            children: [
              _buildHeader(),
              Expanded(
                child: AnimatedSwitcher(
                  // One after the other, not a cross-fade: the page leaving
                  // is gone in 180ms, and the page arriving only starts once
                  // it mostly is (140ms in). Two full pages at half strength
                  // on top of each other read as a slow, smeared exit.
                  duration: const Duration(milliseconds: 400),
                  reverseDuration: const Duration(milliseconds: 180),
                  switchInCurve:
                      const Interval(0.35, 1, curve: Curves.easeOutCubic),
                  switchOutCurve: Curves.easeIn,
                  transitionBuilder: (child, animation) {
                    final incoming =
                        (child.key as ValueKey<int>).value == viewKey;
                    final shift = incoming ? 0.07 : -0.05;
                    return FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: Offset(_dir >= 0 ? shift : -shift, 0),
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    );
                  },
                  child: KeyedSubtree(
                    key: ValueKey(viewKey),
                    child: _buildStep(_step),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
                child: PillButton(
                  label: _cta,
                  onTap: _canContinue ? _advance : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStep(_Step step) {
    return switch (step) {
      _Step.why => _buildWhyStep(),
      _Step.skills => _buildSkillsBeat(),
      _Step.workout => _buildWorkoutBeat(),
      _Step.data => _buildDataBeat(),
      _Step.tracking => _buildTrackingStep(),
      _Step.radar => _buildRadarStep(),
      _Step.aboutYou => _buildAboutYou(),
      _ => _buildProgramQuestion(step.question!),
    };
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
      child: Row(
        children: [
          Visibility(
            visible: _index > 0 || _setup.showingDipTip,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: Pressable(
              onTap: _back,
              semanticLabel: 'Back',
              child: const SizedBox(
                width: 44,
                height: 44,
                child: Icon(
                  Icons.arrow_back_ios_new_rounded,
                  size: 18,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Row(
              children: [
                for (var i = 0; i < _steps.length; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      height: 4,
                      decoration: BoxDecoration(
                        color: i <= _index
                            ? _hue
                            : Colors.white.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          // Mirror the back button's footprint so the progress bar stays
          // centred now that there is no Skip on this side.
          const SizedBox(width: 44, height: 44),
        ],
      ),
    );
  }

  // ── Step 0: what drew them here ──

  /// As many of [_whyOptions] as apply; "Other" unfolds a field for their
  /// own words, which are welcome but not required.
  Widget _buildWhyStep() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _StepHead(
            icon: Icons.auto_awesome_rounded,
            pill: 'BEFORE WE START',
            title: 'What drew you to Forma?',
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 22, bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < _whyOptions.length; i++)
                    _Rise(
                      index: 2 + i,
                      child: _WhyOption(
                        label: _whyOptions[i].label,
                        selected: _why.contains(_whyOptions[i].id),
                        onTap: () => _toggleWhy(_whyOptions[i].id),
                      ),
                    ),
                  // The field unfolds under the list rather than popping in.
                  AnimatedSize(
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: _why.contains(_whyOtherId)
                        ? _buildWhyOtherField()
                        : const SizedBox(width: double.infinity),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _toggleWhy(String id) {
    final picked = !_why.contains(id);
    setState(() => picked ? _why.add(id) : _why.remove(id));
    // The field unfolds while the keyboard rises; once it is full size,
    // one more nudge so the whole of it sits above the keyboard.
    if (picked && id == _whyOtherId) {
      Future.delayed(const Duration(milliseconds: 320), () {
        if (mounted && _why.contains(_whyOtherId)) _revealWhyEnd();
      });
    }
  }

  Widget _buildWhyOtherField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(2, 8, 0, 8),
          child: _FieldCaption('TELL US MORE (OPTIONAL)'),
        ),
        TextField(
          controller: _whyOther,
          focusNode: _whyOtherFocus,
          autofocus: true,
          minLines: 3,
          maxLines: 4,
          maxLength: 120,
          textCapitalization: TextCapitalization.sentences,
          style: const TextStyle(
            fontSize: 16,
            height: 1.4,
            fontWeight: FontWeight.w400,
            color: AppColors.textPrimary,
          ),
          cursorColor: AppColors.accentPrimary,
          decoration: InputDecoration(
            hintText: 'What are you hoping to get out of Forma?',
            hintStyle: const TextStyle(
              fontSize: 16,
              height: 1.4,
              fontWeight: FontWeight.w400,
              color: AppColors.textMuted,
            ),
            counterText: '',
            filled: true,
            fillColor: AppColors.surface,
            contentPadding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide:
                  const BorderSide(color: Colors.transparent, width: 1.5),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide:
                  const BorderSide(color: AppColors.accentPrimary, width: 1.5),
            ),
          ),
        ),
        SizedBox(key: _whyEndKey, height: 8),
      ],
    );
  }

  // ── Steps 1–3: the narrative beats ──

  Widget _buildSkillsBeat() {
    return const _NarrativeSlide(
      title: 'Every skill is a ladder of steps.',
      label: 'PULL-UP SKILL TREE',
      caption: 'Clear a step, unlock the next. Reach your goals skill by '
          'skill.',
      visual: _SkillTreeBeat(),
    );
  }

  Widget _buildWorkoutBeat() {
    return const _NarrativeSlide(
      title: 'Level up exercises as you get stronger.',
      label: "TODAY'S WORKOUT",
      caption: 'When you master a skill, the next one is seamlessly placed '
          'into your workout program.',
      visual: _LevelUpBeat(),
    );
  }

  Widget _buildDataBeat() {
    return const _NarrativeSlide(
      title: 'Your workouts adapt to your progress.',
      label: 'PULL-UP REPS / SESSION',
      caption: 'Drop off for a while and Forma steps the exercise back, then '
          'builds you up again.',
      visual: _AdaptBeat(),
    );
  }

  // ── Step 4: archetype radar ──

  Widget _buildRadarStep() {
    final arch = _archetype;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _StepHead(
            icon: Icons.center_focus_strong_rounded,
            pill: 'A LITTLE BIT ABOUT YOU',
            title: 'What is your aim?',
            sub: 'Drag the dot toward what matters most to you, or leave it '
                'centred for a balanced mix.',
          ),
          Expanded(
            // Centered explicitly — the step column is start-aligned, so the
            // shrink-wrapped radar cluster would otherwise sit at the left.
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _Rise(
                    index: 3,
                    child: _RadarChart(
                      balanced: _balanced,
                      angleDeg: _angleDeg,
                      interactive: true,
                      onChanged: (balanced, angleDeg) => setState(() {
                        _balanced = balanced;
                        _angleDeg = angleDeg;
                      }),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _Rise(
                    index: 4,
                    child: Column(
                      children: [
                        Text(
                          _balanced ? 'BALANCED' : 'YOUR ARCHETYPE',
                          style: _mono(
                            color: AppColors.textMuted,
                            size: 10,
                            spacing: 1.6,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          arch.name,
                          style: TextStyle(
                            fontSize: 23,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                            color: _balanced ? AppColors.textPrimary : arch.hue,
                          ),
                        ),
                        const SizedBox(height: 3),
                        // Two lines are always reserved: the descriptions vary
                        // in length, and letting the block reflow would shove
                        // the radar up and down as you drag.
                        SizedBox(
                          height: 38,
                          child: Text(
                            arch.sub,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              height: 1.45,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ),
                      ],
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

  // ── Step 5: about you ──

  Widget _buildAboutYou() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 0, 26, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _StepHead(
            icon: Icons.person_rounded,
            pill: 'A LITTLE BIT ABOUT YOU',
            title: 'Your profile',
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 18, bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Rise(
                    index: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const _FieldCaption('YOUR AGE'),
                        const SizedBox(height: 12),
                        Center(
                          child: Text(
                            '$_age${_age >= 70 ? '+' : ''}',
                            style: const TextStyle(
                              fontSize: 52,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -2,
                              height: 1,
                              color: AppColors.textPrimary,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        _ObSlider(
                          age: _age,
                          onChanged: (age) => setState(() => _age = age),
                        ),
                        const SizedBox(height: 8),
                        const Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('16', style: _rangeLabelStyle),
                            Text('70+', style: _rangeLabelStyle),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  _Rise(
                    index: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const _FieldCaption('GENDER'),
                        const SizedBox(height: 10),
                        _choiceRow(
                          _genderChoices,
                          _gender,
                          (id) => setState(() => _gender = id),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  _Rise(
                    index: 4,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const _FieldCaption(
                          'HOW OFTEN DO YOU TRAIN PER WEEK?',
                        ),
                        const SizedBox(height: 10),
                        _choiceRow(
                          _freqChoices,
                          _freq,
                          (id) => setState(() => _freq = id),
                        ),
                        const SizedBox(height: 9),
                        const Text(
                          'Any kind of training counts.',
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.5,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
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

  static const _rangeLabelStyle = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w700,
    color: AppColors.textMuted,
  );

  static final _choiceSelectedFill =
      Color.alphaBlend(AppColors.accentSoft, AppColors.bg);

  Widget _choiceRow(
    List<_Choice> choices,
    String? selected,
    ValueChanged<String> onTap,
  ) {
    return Row(
      children: [
        for (var i = 0; i < choices.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            flex: choices[i].flex,
            child: Pressable(
              onTap: () => onTap(choices[i].id),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                height: 48,
                decoration: BoxDecoration(
                  // Opaque at both ends: easing from a solid fill to a
                  // see-through one passes through a bright half-blue, which
                  // reads as a flash on every tap.
                  color: selected == choices[i].id
                      ? _choiceSelectedFill
                      : AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: selected == choices[i].id
                        ? AppColors.accentPrimary
                        : AppColors.divider,
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  choices[i].label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: selected == choices[i].id
                        ? AppColors.accentPrimary
                        : AppColors.textSecondary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  // ── Step 6: the tracking ask ──

  /// The dialog that follows is Apple's, in Apple's words; this page says
  /// in ours what the permission is for, so the ask is not the first thing
  /// seen.
  Widget _buildTrackingStep() {
    return const Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _StepHead(
            icon: Icons.campaign_rounded,
            pill: 'ONE QUICK QUESTION',
            title: 'Help Forma reach more people like you.',
            sub: 'Next, iOS will ask whether Forma may track your activity. '
                'Allowing it shows us which ads bring in people who '
                'actually train, nothing more.',
          ),
          SizedBox(height: 26),
          _Rise(
            index: 3,
            child: _TrackingPoint(
              icon: Icons.lock_outline_rounded,
              text: 'Your workouts and progress stay private.',
            ),
          ),
          _Rise(
            index: 4,
            child: _TrackingPoint(
              icon: Icons.tune_rounded,
              text: 'Nothing in the app changes with your answer.',
            ),
          ),
          _Rise(
            index: 5,
            child: _TrackingPoint(
              icon: Icons.settings_outlined,
              text: 'Change your mind any time in iOS Settings.',
            ),
          ),
        ],
      ),
    );
  }

  // ── Steps 7–10: the program questions ──

  Widget _buildProgramQuestion(ProgramSetupQuestion question) {
    final head = _setup.headFor(question);
    // What this page is, fixed as it is built: the transition keeps the
    // outgoing page on screen, and it must go on being this one.
    final viewKey = _viewKey;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _StepHead(
            icon: _programIcons[question]!,
            pill: 'YOUR PROGRAM',
            title: head.title,
            sub: head.sub,
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 20, bottom: 12),
              child: _Rise(
                index: 3,
                child: ProgramSetupStep(
                  controller: _setup,
                  question: question,
                  showDipTip: _setup.showingDipTip,
                  isCurrent: () => _viewKey == viewKey,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Entrance stagger ────────────────────────────────────────────────────────

/// Fades and lifts its child into place, [index] slots after the slide opens.
class _Rise extends StatefulWidget {
  final int index;
  final Widget child;

  const _Rise({required this.index, required this.child});

  @override
  State<_Rise> createState() => _RiseState();
}

class _RiseState extends State<_Rise> with SingleTickerProviderStateMixin {
  static const _riseMs = 500;
  static const _stepMs = 70;

  late final int _delayMs = 60 + widget.index * _stepMs;
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _delayMs + _riseMs),
  );

  late final Animation<double> _animation = CurvedAnimation(
    parent: _controller,
    curve: Interval(
      _delayMs / (_delayMs + _riseMs),
      1,
      curve: Curves.easeOutCubic,
    ),
  );

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // Reduce Motion: everything is simply in place, no stagger.
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _animation,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.18),
          end: Offset.zero,
        ).animate(_animation),
        child: widget.child,
      ),
    );
  }
}

// ── Steps 1–3: narrative slide shell ────────────────────────────────────────

class _NarrativeSlide extends StatelessWidget {
  final String title;
  final String label;
  final String caption;
  final Widget visual;

  const _NarrativeSlide({
    required this.title,
    required this.label,
    required this.caption,
    required this.visual,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 6, 26, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Rise(index: 1, child: Text(title, style: _titleStyle)),
          Expanded(
            child: _Rise(
              index: 2,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 2, bottom: 9),
                    child: Text(
                      label,
                      style: _mono(color: AppColors.textMuted, size: 10),
                    ),
                  ),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: AppColors.bg,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppColors.divider),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x99000000),
                          offset: Offset(0, 18),
                          blurRadius: 34,
                          spreadRadius: -18,
                        ),
                      ],
                    ),
                    child: visual,
                  ),
                ],
              ),
            ),
          ),
          _Rise(
            index: 3,
            child: Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 4),
              child: Text(caption, style: _captionStyle),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Step 1: the real skill-tree map, filling in ─────────────────────────────

/// The Pullups tree drawn by the same [SkillTreeMap] the Skills tab uses,
/// walked forward along one route (One Arm) a step at a time: the working
/// node's rep ring fills, rests a beat at full, and only then does the node
/// clear and the next take over — the rest keeps the hand-off from reading as
/// a jump.
class _SkillTreeBeat extends StatefulWidget {
  const _SkillTreeBeat();

  @override
  State<_SkillTreeBeat> createState() => _SkillTreeBeatState();
}

class _SkillTreeBeatState extends State<_SkillTreeBeat>
    with SingleTickerProviderStateMixin {
  static const _branchId = 'one_arm';

  static const _slotMs = 520;

  /// Fraction of a slot spent filling; the remainder holds the ring at full so
  /// the node clearing lands as a beat rather than a jolt.
  static const _fillPortion = 0.74;

  /// Steps of the list kept on screen at once.
  static const _visibleRows = 3;
  static const _rowHeight = 34.0;

  static final List<String> _path =
      SkillCategoryCatalog.pullups.trainingPaths[_branchId]!;

  /// Every step of the route gets a slot, plus one that holds the finished
  /// tree before the loop starts over.
  static final int _slots = _path.length + 1;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _slots * _slotMs),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Map<String, ExerciseStatus> _progressAt(int cleared) => {
        for (var i = 0; i < cleared; i++) _path[i]: ExerciseStatus.mastered,
        if (cleared < _path.length) _path[cleared]: ExerciseStatus.active,
      };

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final raw = _controller.value * _slots;
        final cleared = raw.floor().clamp(0, _slots - 1);
        // The last slot is the hold: the tree simply sits on what it cleared.
        final fill = cleared >= _slots - 1
            ? 0.0
            : Curves.easeOutSine
                .transform(((raw - cleared) / _fillPortion).clamp(0.0, 1.0));

        final full = TreeVizModel.fromCategory(
          category: SkillCategoryCatalog.pullups,
          progressMap: _progressAt(cleared),
          activeBranchId: _branchId,
        );

        final map = SkillTreeMap(
          viz: TreeVizModel(
            spine: full.spine,
            branches: [
              // The whole fan stays drawn — it is what makes this read as a
              // roadmap — but only the goal route advances. Left alone, clearing
              // the foundation opens every branch's first step at once, and
              // four routes appear to progress together.
              for (final branch in full.branches)
                if (branch.id == _branchId)
                  branch
                else
                  TreeVizBranch(
                    id: branch.id,
                    label: branch.label,
                    states: List.filled(
                      branch.states.length,
                      TreeNodeState.locked,
                    ),
                    isActive: false,
                  ),
            ],
          ),
          fillPct: fill,
          maxHeight: 150,
        );

        return Column(
          children: [
            map,
            const SizedBox(height: 14),
            const Divider(height: 1, color: AppColors.divider),
            const SizedBox(height: 6),
            _buildRouteList(cleared),
          ],
        );
      },
    );
  }

  /// The steps of the route, windowed to three rows and scrolled so the one
  /// being trained sits in the middle — it tracks the node the map is filling.
  Widget _buildRouteList(int cleared) {
    // A blank row leads the strip so the step being trained can sit in the
    // middle slot from the very first one, rather than starting at the top.
    final maxTop = (_path.length + 1 - _visibleRows).clamp(0, _path.length);
    final top = cleared.clamp(0, maxTop) * _rowHeight;

    return SizedBox(
      height: _rowHeight * _visibleRows,
      child: ShaderMask(
        // Rows dissolve at the window's edges instead of being cut off, so the
        // list reads as a strip moving past rather than a clipped box.
        shaderCallback: (bounds) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0x00FFFFFF),
            Color(0xFFFFFFFF),
            Color(0xFFFFFFFF),
            Color(0x00FFFFFF),
          ],
          stops: [0, 0.16, 0.84, 1],
        ).createShader(bounds),
        blendMode: BlendMode.dstIn,
        child: ClipRect(
          child: Stack(
            children: [
              AnimatedPositioned(
                // The loop restarting is a cut, not a step: gliding all the
                // way back would read as a rewind.
                duration: cleared == 0
                    ? Duration.zero
                    : const Duration(milliseconds: 420),
                curve: Curves.easeOutCubic,
                left: 0,
                right: 0,
                top: -top,
                child: Column(
                  children: [
                    const SizedBox(height: _rowHeight),
                    for (var i = 0; i < _path.length; i++)
                      _RouteStepRow(
                        name: ExerciseCatalog.findById(_path[i])?.name ?? '',
                        state: i < cleared
                            ? TreeNodeState.done
                            : i == cleared
                                ? TreeNodeState.cur
                                : TreeNodeState.locked,
                        height: _rowHeight,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One step of the route: a state dot, the exercise, and where it stands.
/// Everything animates so a step changing hands reads as a change, not a
/// repaint.
class _RouteStepRow extends StatelessWidget {
  final String name;
  final TreeNodeState state;
  final double height;

  const _RouteStepRow({
    required this.name,
    required this.state,
    required this.height,
  });

  Color get _color => switch (state) {
        TreeNodeState.done => AppColors.green,
        TreeNodeState.cur => AppColors.accentBright,
        _ => AppColors.textMuted,
      };

  String get _label => switch (state) {
        TreeNodeState.done => 'MASTERED',
        TreeNodeState.cur => 'ACTIVE',
        _ => 'LOCKED',
      };

  @override
  Widget build(BuildContext context) {
    const duration = Duration(milliseconds: 260);
    final locked = state == TreeNodeState.locked;

    return SizedBox(
      height: height,
      child: Row(
        children: [
          SizedBox(
            width: 16,
            child: Center(
              child: AnimatedContainer(
                duration: duration,
                width: state == TreeNodeState.cur ? 9 : 7,
                height: state == TreeNodeState.cur ? 9 : 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: locked ? AppColors.surface3 : _color,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: AnimatedDefaultTextStyle(
              duration: duration,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: locked ? FontWeight.w600 : FontWeight.w700,
                letterSpacing: -0.2,
                color: locked ? AppColors.textMuted : AppColors.textPrimary,
              ),
              child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
          const SizedBox(width: 10),
          // The colour eases, the word itself cuts. Cross-fading the two
          // labels stacks them and renders as garbled text mid-swap.
          AnimatedDefaultTextStyle(
            duration: duration,
            style: _mono(
              color: locked ? AppColors.textMuted : _color,
              size: 9,
              spacing: 1,
            ),
            child: Text(_label),
          ),
        ],
      ),
    );
  }
}

// ── Step 2: reps build until the exercise levels up ─────────────────────────

class _LevelUpBeat extends StatefulWidget {
  const _LevelUpBeat();

  @override
  State<_LevelUpBeat> createState() => _LevelUpBeatState();
}

class _LevelUpBeatState extends State<_LevelUpBeat> {
  /// Three real steps of the Pullups tree, in the order the program hands
  /// them out.
  static const _sequence = [
    'Assisted Pull Ups',
    'Pull Ups',
    'Close Grip Pull Ups',
  ];
  static const _startReps = 5;
  static const _targetReps = 8;

  int _index = 0;
  int _reps = _startReps;
  bool _levelling = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _tick();
  }

  /// One state change per call, then re-arms itself.
  void _tick() {
    final Duration delay;
    if (_levelling) {
      delay = const Duration(milliseconds: 1500);
    } else if (_reps >= _targetReps) {
      delay = const Duration(milliseconds: 600);
    } else {
      delay = const Duration(milliseconds: 640);
    }

    _timer = Timer(delay, () {
      if (!mounted) return;
      setState(() {
        if (_levelling) {
          _levelling = false;
          _index = (_index + 1) % _sequence.length;
          _reps = _startReps;
        } else if (_reps >= _targetReps) {
          _levelling = true;
        } else {
          _reps++;
        }
      });
      _tick();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The card body and the level-up burst never share the frame — they swap,
    // so the burst can never read on top of legible text.
    return Column(
      children: [
        SizedBox(
          height: 76,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 280),
            child: _levelling ? _buildBurst() : _buildCardBody(),
          ),
        ),
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < _sequence.length; i++) ...[
              if (i > 0)
                Container(
                  width: 16,
                  height: 2,
                  margin: const EdgeInsets.symmetric(horizontal: 5),
                  decoration: BoxDecoration(
                    color: i <= _index
                        ? AppColors.accentPrimary
                        : AppColors.surface2,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                width: i == _index ? 10 : 8,
                height: i == _index ? 10 : 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i == _index
                      ? AppColors.accentPrimary
                      : i < _index
                          ? AppColors.green
                          : AppColors.surface2,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildCardBody() {
    final progress = (_reps - _startReps) / (_targetReps - _startReps);

    return Column(
      key: const ValueKey('card'),
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AppColors.accentSoft,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppColors.accentPrimary.withValues(alpha: 0.28),
                ),
              ),
              alignment: Alignment.center,
              child: const Icon(
                Icons.fitness_center_rounded,
                size: 23,
                color: AppColors.accentPrimary,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _sequence[_index],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      const Text(
                        '3 × ',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textMuted,
                        ),
                      ),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 260),
                        transitionBuilder: (child, animation) =>
                            ScaleTransition(
                          scale: animation,
                          child: FadeTransition(
                            opacity: animation,
                            child: child,
                          ),
                        ),
                        child: Text(
                          '$_reps',
                          key: ValueKey(_reps),
                          style: _mono(
                            color: AppColors.accentPrimary,
                            size: 13,
                            spacing: 0,
                            weight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const Text(
                        ' reps',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: progress),
            duration: const Duration(milliseconds: 520),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) => LinearProgressIndicator(
              value: value,
              minHeight: 8,
              backgroundColor: AppColors.surface2,
              valueColor: const AlwaysStoppedAnimation(AppColors.accentPrimary),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBurst() {
    return Column(
      key: const ValueKey('burst'),
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: AppColors.accentSoft,
            shape: BoxShape.circle,
            border: Border.all(
              color: AppColors.accentPrimary.withValues(alpha: 0.28),
            ),
          ),
          alignment: Alignment.center,
          child: const Icon(
            Icons.arrow_upward_rounded,
            size: 24,
            color: AppColors.accentPrimary,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'LEVEL UP',
          style: _mono(
            color: AppColors.accentPrimary,
            size: 12.5,
            spacing: 2.5,
            weight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}

// ── Step 3: the reps graph drives the plan both ways ────────────────────────

class _AdaptBeat extends StatefulWidget {
  const _AdaptBeat();

  @override
  State<_AdaptBeat> createState() => _AdaptBeatState();
}

class _AdaptBeatState extends State<_AdaptBeat>
    with SingleTickerProviderStateMixin {
  static const _climbing = [40.0, 47, 53, 61, 67, 75, 83];
  static const _dropping = [83.0, 77, 65, 53, 43, 34, 27];

  static const _morphMs = 1150;
  static const _holdMs = 1500;
  static const _cycleMs = 2 * (_morphMs + _holdMs);

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: _cycleMs),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value * _cycleMs;

        // climb → hold high → drop → hold low, then round again.
        final bool down;
        final double phase;
        if (t < _morphMs) {
          down = true;
          phase = t / _morphMs;
        } else if (t < _morphMs + _holdMs) {
          down = true;
          phase = 1;
        } else if (t < 2 * _morphMs + _holdMs) {
          down = false;
          phase = (t - _morphMs - _holdMs) / _morphMs;
        } else {
          down = false;
          phase = 1;
        }

        final eased = Curves.easeInOutQuad.transform(phase.clamp(0.0, 1.0));
        final from = down ? _climbing : _dropping;
        final to = down ? _dropping : _climbing;
        final values = [
          for (var i = 0; i < from.length; i++)
            from[i] + (to[i] - from[i]) * eased,
        ];

        final hue = down ? AppColors.amber : AppColors.green;
        final swapFrom = down ? 'Pull Ups' : 'Assisted Pull Ups';
        final swapTo = down ? 'Assisted Pull Ups' : 'Pull Ups';

        return Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(9, 4, 9, 4),
              decoration: BoxDecoration(
                color: hue.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: hue.withValues(alpha: 0.3)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    down
                        ? Icons.arrow_drop_down_rounded
                        : Icons.arrow_drop_up_rounded,
                    size: 16,
                    color: hue,
                  ),
                  const SizedBox(width: 2),
                  Text(
                    down ? 'dropping' : 'climbing',
                    style: _mono(color: hue, size: 10, spacing: 0),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 94,
              width: double.infinity,
              child: CustomPaint(
                painter: _RepsGraphPainter(values: values, hue: hue),
              ),
            ),
            const SizedBox(height: 8),
            const Icon(
              Icons.arrow_downward_rounded,
              size: 18,
              color: AppColors.surface3,
            ),
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 13),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.divider),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      swapFrom,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Icon(
                      down
                          ? Icons.arrow_downward_rounded
                          : Icons.arrow_upward_rounded,
                      size: 16,
                      color: hue,
                    ),
                  ),
                  Flexible(
                    child: Text(
                      swapTo,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _RepsGraphPainter extends CustomPainter {
  final List<double> values;
  final Color hue;

  const _RepsGraphPainter({required this.values, required this.hue});

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 6.0;
    final baseline = size.height - 12;
    final span = (size.width - 2 * pad) / (values.length - 1);
    final points = [
      for (var i = 0; i < values.length; i++)
        Offset(pad + i * span, baseline - (values[i] / 100) * (baseline - 6)),
    ];

    canvas.drawLine(
      Offset(pad, baseline),
      Offset(size.width - pad, baseline),
      Paint()
        ..color = AppColors.divider
        ..strokeWidth = 1,
    );

    final area = Path()..moveTo(points.first.dx, baseline);
    for (final point in points) {
      area.lineTo(point.dx, point.dy);
    }
    area
      ..lineTo(points.last.dx, baseline)
      ..close();
    canvas.drawPath(area, Paint()..color = hue.withValues(alpha: 0.12));

    final line = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      line.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = hue,
    );

    canvas.drawCircle(points.last, 4, Paint()..color = hue);
  }

  @override
  bool shouldRepaint(_RepsGraphPainter oldDelegate) =>
      oldDelegate.hue != hue || !listEquals(oldDelegate.values, values);
}

// ── Shared step header ──────────────────────────────────────────────────────

/// Accent pill, headline, and an optional supporting line — the shape the
/// question steps share.
class _StepHead extends StatelessWidget {
  final IconData icon;
  final String pill;
  final String title;
  final String? sub;

  const _StepHead({
    required this.icon,
    required this.pill,
    required this.title,
    this.sub,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Rise(
          index: 0,
          child: Container(
            padding: const EdgeInsets.fromLTRB(9, 6, 12, 6),
            decoration: BoxDecoration(
              color: AppColors.accentSoft,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: AppColors.accentPrimary.withValues(alpha: 0.28),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: AppColors.accentPrimary),
                const SizedBox(width: 7),
                Text(pill, style: _mono(color: AppColors.accentPrimary)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 13),
        _Rise(
          index: 1,
          child: Text(
            title,
            style: _titleStyle.copyWith(fontSize: 27, height: 1.08),
          ),
        ),
        if (sub != null) ...[
          const SizedBox(height: 8),
          _Rise(index: 2, child: Text(sub!, style: _captionStyle)),
        ],
      ],
    );
  }
}

/// One answer to "What drew you to Forma?": a card with the tick box on
/// the left, where eye and thumb meet, and the answer beside it.
class _WhyOption extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _WhyOption({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  /// The design's 10% accent over the page, flattened to one opaque colour.
  static final _selectedFill = Color.alphaBlend(
    AppColors.accentPrimary.withValues(alpha: 0.10),
    AppColors.bg,
  );

  @override
  Widget build(BuildContext context) {
    // Not a Pressable: its press dim and shrink, right for a small chip,
    // read as a blink across a card this wide — the ring is feedback enough.
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        checked: selected,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: AnimatedContainer(
            // A pick lights up quickly; an unpicked card goes out at once.
            duration: Duration(milliseconds: selected ? 120 : 0),
            padding: const EdgeInsets.all(16),
            // Both ends of each lerp are opaque and share a hue, so the
            // change is the only thing that moves: a fill lerped towards a
            // translucent tint dips dark as the page shows through, and a
            // ring lerped from Colors.transparent passes through black.
            decoration: BoxDecoration(
              color: selected ? _selectedFill : AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                width: 1.5,
                color: selected
                    ? AppColors.accentPrimary
                    : AppColors.accentPrimary.withValues(alpha: 0),
              ),
            ),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: Duration(milliseconds: selected ? 120 : 0),
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    // A square, not a radio's circle: more than one can
                    // be ticked.
                    borderRadius: BorderRadius.circular(7),
                    color: selected
                        ? AppColors.accentPrimary
                        : AppColors.accentPrimary.withValues(alpha: 0),
                    border: Border.all(
                      width: 2,
                      color: selected
                          ? AppColors.accentPrimary
                          : Colors.white.withValues(alpha: 0.16),
                    ),
                  ),
                  child: selected
                      ? const Icon(
                          Icons.check_rounded,
                          size: 16,
                          color: Colors.white,
                        )
                      : null,
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                      letterSpacing: -0.16,
                      color: AppColors.textPrimary,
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
}

/// One line of the tracking page: an icon in a soft tile, and what it
/// promises.
class _TrackingPoint extends StatelessWidget {
  final IconData icon;
  final String text;

  const _TrackingPoint({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.accentSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 19, color: AppColors.accentPrimary),
          ),
          const SizedBox(width: 13),
          Expanded(child: Text(text, style: _captionStyle)),
        ],
      ),
    );
  }
}

class _FieldCaption extends StatelessWidget {
  final String text;

  const _FieldCaption(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        letterSpacing: 1,
        color: AppColors.textMuted,
      ),
    );
  }
}

// ── Age slider ──────────────────────────────────────────────────────────────

/// The age slider: the platform's own [Slider] under the onboarding skin —
/// 8pt track, white 24pt thumb ringed in the accent — so it reads as a
/// slider to assistive tech, announces "28 years", and ticks once per year.
class _ObSlider extends StatelessWidget {
  static const int minAge = 16;
  static const int maxAge = 70;

  final int age;
  final ValueChanged<int> onChanged;

  const _ObSlider({required this.age, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return SliderTheme(
      data: SliderThemeData(
        trackHeight: 8,
        activeTrackColor: AppColors.accentPrimary,
        inactiveTrackColor: AppColors.surface2,
        secondaryActiveTrackColor: AppColors.accentPrimary,
        thumbColor: Colors.white,
        overlayColor: AppColors.accentPrimary.withValues(alpha: 0.12),
        trackShape: const RoundedRectSliderTrackShape(),
        thumbShape: const _ObThumb(),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
        tickMarkShape: SliderTickMarkShape.noTickMark,
        showValueIndicator: ShowValueIndicator.never,
      ),
      child: Slider(
        value: age.toDouble(),
        min: minAge.toDouble(),
        max: maxAge.toDouble(),
        divisions: maxAge - minAge,
        padding: const EdgeInsets.symmetric(vertical: 3),
        semanticFormatterCallback: (value) =>
            '${value.round()}${value.round() >= maxAge ? '+' : ''} years',
        onChanged: (value) {
          final next = value.round();
          if (next == age) return;
          HapticFeedback.selectionClick();
          onChanged(next);
        },
      ),
    );
  }
}

/// The slider's thumb: a white disc with the accent ring and a soft drop.
class _ObThumb extends SliderComponentShape {
  const _ObThumb();

  static const double _radius = 12;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      const Size.fromRadius(_radius);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    canvas.drawCircle(
      center + const Offset(0, 2),
      _radius,
      Paint()
        ..color = const Color(0x80000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawCircle(center, _radius, Paint()..color = Colors.white);
    canvas.drawCircle(
      center,
      _radius - 1.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = AppColors.accentPrimary,
    );
  }
}

// ── Aim chips ───────────────────────────────────────────────────────────────

// ── Radar chart ─────────────────────────────────────────────────────────────

class _RadarChart extends StatelessWidget {
  static const double defaultRadius = 96;
  static const double _margin = 40; // room for the axis labels

  /// SKILLS and PHYSIQUE sit above and below the ring and need little room;
  /// STRENGTH and MOBILITY sit beside it and need their whole width.
  static const double _sideMargin = 68;

  final bool balanced;
  final double angleDeg;
  final bool interactive;
  final void Function(bool balanced, double angleDeg)? onChanged;

  /// Ring radius; the chart is 2 × (radius + label margin) on each side.
  static const double radius = defaultRadius;

  const _RadarChart({
    required this.balanced,
    required this.angleDeg,
    required this.interactive,
    this.onChanged,
  });

  /// The chart's height for a given ring radius.
  static double sideFor(double radius) => 2 * (radius + _margin);

  void _handle(Offset local, Size size) {
    final delta = local - size.center(Offset.zero);
    if (delta.distance < radius * 0.3) {
      onChanged!(true, angleDeg);
    } else {
      onChanged!(false, math.atan2(delta.dy, delta.dx) * 180 / math.pi);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = Size(2 * (radius + _sideMargin), sideFor(radius));
    final chart = SizedBox(
      width: size.width,
      height: size.height,
      child: CustomPaint(
        painter: _RadarPainter(
          balanced: balanced,
          angleDeg: angleDeg,
          radius: radius,
        ),
      ),
    );

    final archetype = balanced
        ? _balancedArchetype
        : _archetypes[_nearestArchetypeIndex(angleDeg)];
    if (!interactive) {
      return Semantics(
        label: 'Aim radar',
        value: archetype.name,
        image: true,
        child: chart,
      );
    }
    return Semantics(
      label: 'Aim radar. Drag the dot toward what matters most, or use the '
          'options below it.',
      value: archetype.name,
      child: GestureDetector(
        onPanDown: (d) => _handle(d.localPosition, size),
        onPanUpdate: (d) => _handle(d.localPosition, size),
        child: chart,
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  final bool balanced;
  final double angleDeg;
  final double radius;

  _RadarPainter({
    required this.balanced,
    required this.angleDeg,
    required this.radius,
  });

  Offset _pt(Offset c, double deg, double r) {
    final rad = deg * math.pi / 180;
    return c + Offset(math.cos(rad) * r, math.sin(rad) * r);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final sel = _archetypes[_nearestArchetypeIndex(angleDeg)];
    final hue = balanced ? AppColors.accentPrimary : sel.hue;

    final grid = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = Colors.white.withValues(alpha: 0.07);
    for (final f in [0.34, 0.67, 1.0]) {
      canvas.drawCircle(c, radius * f, grid);
    }
    for (final axis in _radarAxes) {
      canvas.drawLine(c, _pt(c, axis.deg, radius), grid);
    }

    // Selected-archetype wedge.
    if (!balanced) {
      const half = 22.5;
      final wedge = Path()
        ..moveTo(c.dx, c.dy)
        ..lineTo(_pt(c, sel.dir - half, radius * 0.92).dx,
            _pt(c, sel.dir - half, radius * 0.92).dy)
        ..lineTo(_pt(c, sel.dir, radius * 0.92).dx,
            _pt(c, sel.dir, radius * 0.92).dy)
        ..lineTo(_pt(c, sel.dir + half, radius * 0.92).dx,
            _pt(c, sel.dir + half, radius * 0.92).dy)
        ..close();
      canvas.drawPath(
        wedge,
        Paint()..color = hue.withValues(alpha: 0.22),
      );
      canvas.drawPath(
        wedge,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..strokeJoin = StrokeJoin.round
          ..color = hue.withValues(alpha: 0.55),
      );
    }

    // Archetype anchor dots.
    for (var i = 0; i < _archetypes.length; i++) {
      final on = !balanced && _archetypes[i] == sel;
      canvas.drawCircle(
        _pt(c, _archetypes[i].dir, radius * 0.92),
        on ? 4 : 3,
        Paint()
          ..color =
              on ? _archetypes[i].hue : Colors.white.withValues(alpha: 0.22),
      );
    }

    // Centre ("balanced") target.
    if (balanced) {
      canvas.drawCircle(
        c,
        9,
        Paint()..color = AppColors.accentPrimary.withValues(alpha: 0.22),
      );
    }
    canvas.drawCircle(
      c,
      9,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = balanced
            ? AppColors.accentPrimary
            : Colors.white.withValues(alpha: 0.2),
    );

    // Axis labels.
    for (final axis in _radarAxes) {
      final painter = TextPainter(
        text: TextSpan(
          text: axis.label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
            color: axis.hue.withValues(alpha: 0.9),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      // Anchored by the edge nearest the ring, so a wide label beside it
      // grows outward instead of back across the circle.
      final rad = axis.deg * math.pi / 180;
      final reach = (math.cos(rad) * painter.width / 2).abs() +
          (math.sin(rad) * painter.height / 2).abs();
      final pos = _pt(c, axis.deg, radius + 12 + reach);
      painter.paint(
        canvas,
        pos - Offset(painter.width / 2, painter.height / 2),
      );
    }

    // Drag dot.
    final dot = balanced ? c : _pt(c, angleDeg, radius * 0.92);
    canvas.drawCircle(dot, 14, Paint()..color = hue.withValues(alpha: 0.25));
    canvas.drawCircle(dot, 8.5, Paint()..color = Colors.white);
    canvas.drawCircle(
      dot,
      8.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = hue,
    );
  }

  @override
  bool shouldRepaint(_RadarPainter oldDelegate) {
    return oldDelegate.balanced != balanced || oldDelegate.angleDeg != angleDeg;
  }
}
