import 'dart:async';

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/format/dates.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/polished.dart';
import '../../core/widgets/reorder_exercises_page.dart';
import '../../core/widgets/type_led.dart';
import '../../data/catalog/exercise_catalog.dart';
import '../../data/models/exercise_model.dart';
import '../../data/models/exercise_log_model.dart';
import '../../data/models/exercise_progress_model.dart';
import '../../data/models/training_program_model.dart';
import '../../data/services/analytics_service.dart';
import '../../data/services/auth_service.dart';
import '../../data/services/dev_clock_service.dart';
import '../../data/services/exercise_log_service.dart';
import '../../data/services/exercise_progression_service.dart';
import '../../data/services/live_activity_service.dart';
import '../../data/services/onboarding_service.dart';
import '../../data/services/poor_form_hint_service.dart';
import '../../data/services/progress_service.dart';
import '../../data/services/training_program_store_service.dart';
import '../../data/services/user_profile_service.dart';
import '../../data/services/weight_unit_service.dart';
import '../../data/services/workout_notification_service.dart';
import '../../data/services/workout_rest_preferences_service.dart';
import '../exercises/exercise_detail_view.dart';
import '../exercises/exercise_picker_view.dart';
import '../progress/insights_metrics.dart';
import 'completed_workout_model.dart';
import 'workout_analytics.dart';
import 'finished_workout_view.dart';
import 'hold_timer_view.dart';
import 'program_day_items.dart';
import 'program_skill_wheel_view.dart';
import 'workout_muscles.dart';

const _workoutDanger = Color(0xFFF2564A);

/// Side padding of the workout list. A logged set's tint bleeds back out by
/// exactly this much so it reaches the edge of the screen.
const _workoutSidePadding = 22.0;

/// Shown in the LAST column when the exercise has never been logged.
const _noPreviousLabel = '–';

/// The rest bar's own height, above the safe area: its progress track, its
/// padding and the controls. The list keeps this much clear at its foot so
/// the last set is never parked underneath it.
const _restBarProgressHeight = 3.0;
const _restBarControlHeight = 40.0;
const _restBarHeight = _restBarProgressHeight + 20 + _restBarControlHeight;

/// Set fields take a number off the keypad and nothing else. Left to itself
/// iOS offers Paste and Scan Text on a tap, and pointing a camera at a rep
/// count is not a thing anybody is doing mid-set.
Widget _noContextMenu(BuildContext context, EditableTextState state) =>
    const SizedBox.shrink();

/// Rest presets offered by the rest sheet (seconds). "0" means off.
const _restOptions = <int>[0, 30, 60, 90, 120, 150, 180];

/// Which exercise the Live Activity shows, as an index into the session's
/// list, given whether each one still [hasOpenSet] and where the last ticked
/// set was ([lastLoggedIndex], null or negative when there is none).
///
/// It stays with the exercise being trained, then moves on to the next one
/// down the list with a set open. Exercises skipped above it come back only
/// once nothing below is left; with every set done it rests on the last.
@visibleForTesting
int? activityExerciseIndex({
  required List<bool> hasOpenSet,
  required int? lastLoggedIndex,
}) {
  if (hasOpenSet.isEmpty) return null;
  final from =
      lastLoggedIndex == null || lastLoggedIndex < 0 ? 0 : lastLoggedIndex;
  for (var i = from; i < hasOpenSet.length; i++) {
    if (hasOpenSet[i]) return i;
  }
  for (var i = 0; i < from; i++) {
    if (hasOpenSet[i]) return i;
  }
  return hasOpenSet.length - 1;
}

class LiveWorkoutView extends StatefulWidget {
  final DailyTrainingRecommendation recommendation;

  const LiveWorkoutView({
    super.key,
    required this.recommendation,
  });

  @override
  State<LiveWorkoutView> createState() => _LiveWorkoutViewState();
}

class _LiveWorkoutViewState extends State<LiveWorkoutView>
    with WidgetsBindingObserver {
  final _progressService = ProgressService();
  final _devClockService = DevClockService();
  final _restPreferencesService = WorkoutRestPreferencesService();
  final _liveActivityService = LiveActivityService.instance;
  final _programStoreService = TrainingProgramStoreService();
  final _exerciseLogService = ExerciseLogService();
  final _profileService = UserProfileService();

  late final DateTime _startedAt;

  /// Ties this session's analytics start and finish events together; the
  /// database session id is only born when the finish screen saves.
  late final String _analyticsWorkoutId;
  late List<TrainingRecommendationItem> _sessionItems;
  late Map<String, List<_WorkoutSetDraft>> _setDrafts;

  /// Every rest the user has picked, by exercise id — not only this
  /// session's exercises, so one added or swapped in mid-workout has its own.
  /// Read through [_restFor], which gives the default to the rest.
  Map<String, int> _restSecondsByExercise = {};
  final Map<String, ValueNotifier<List<ExerciseSet>>> _liveSetNotifiers = {};
  Map<String, ExerciseStatus> _progressMap = {};
  Map<String, ExerciseProgress> _progressRows = {};

  /// Sets logged the last time each exercise was trained, keyed by exercise
  /// id. Fills the LAST column and pre-fills the kg field.
  Map<String, List<ExerciseSet>> _lastSets = {};
  MasteryTargetSettings _masterySettings = MasteryTargetSettings.defaults;
  double? _bodyweightKg;
  _ActiveRestTimer? _activeRestTimer;
  Timer? _ticker;
  Duration _pausedDuration = Duration.zero;
  Duration? _pausedRestRemaining;
  DateTime? _pausedAt;
  bool _isRunning = true;

  /// The exercise a set was last ticked on. The Live Activity follows it, so
  /// an exercise skipped earlier in the list does not hold the lock screen.
  String? _lastLoggedExerciseId;

  /// The band under the header (duration, muscles worked). Its cross hides
  /// it; the list coming back to its top brings it back.
  bool _statusStripHidden = false;
  final _listController = ScrollController();

  /// Draws the muscle figures on the female body.
  bool _femaleFigure = false;

  /// Whether the line that teaches press and hold on the tick is still due.
  /// It sits under the exercise a set was last ticked on (the first one until
  /// then), and goes for good once a form has been picked that way.
  final _poorFormHintService = PoorFormHintService();
  bool _showPoorFormHint = false;

  /// Number of reps fields currently focused; drives the hide-keyboard button.
  int _repFocusCount = 0;

  /// Set when the session's exercises or sets no longer match the planned day.
  /// Edits live only for this session — the program plan is never written —
  /// but the flag still guards the user's drafts against being rebuilt when
  /// ladder targets arrive late.
  bool _planEdited = false;

  String? _toast;
  Timer? _toastTimer;

  /// Unfinished-workout draft: every edit is written to local storage under
  /// a key for this day's workout, and an unfinished one is offered back when
  /// the same workout is opened again. Cleared when the workout is finished
  /// or discarded.
  Timer? _draftSaveTimer;

  /// The set the Live Activity's own button just ticked, held on the
  /// activity with a green check for a beat before the state moves on.
  ({
    String exerciseName,
    int setNumber,
    int totalSets,
    String repGoalLabel
  })? _activityFlash;
  Timer? _activityFlashTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // A profile edit mid-session must reach the "+% bodyweight" goal chips,
    // so the bodyweight is live rather than a one-time fetch.
    UserProfileService.bodyweightKgNotifier.addListener(_onBodyweightChanged);
    _devClockService.loadOffset();
    _startedAt = DateTime.now();
    _analyticsWorkoutId =
        '${DateTime.now().microsecondsSinceEpoch}-${identityHashCode(this)}';
    _sessionItems = List.of(widget.recommendation.items);
    AnalyticsService.screen('live_workout');
    AnalyticsService.capture('workout_started', properties: {
      'workout_client_id': _analyticsWorkoutId,
      'session_type': widget.recommendation.sessionType.dbValue,
      'program_type': widget.recommendation.programType.dbValue,
      'is_planned': widget.recommendation.affectsSchedule,
      'exercise_count': widget.recommendation.items.length,
    });
    _setDrafts = {
      for (final item in _sessionItems)
        item.exercise.id: _initialSetDrafts(item),
    };
    _setWakelock(true);
    _poorFormHintService.beginWorkout().then((show) {
      if (show && mounted) setState(() => _showPoorFormHint = true);
    });
    _restoreDraft();
    _loadProgressMap();
    _loadRestPreferences();
    _loadLastSessions();
    _loadFigure();
    _listController.addListener(_onListScrolled);
    // Ask once, up front — the first background rest alert must not be the
    // moment we discover notifications were never allowed.
    _requestAlertPermissions();
    _liveActivityService.onAction = _handleLiveActivityAction;
    _liveActivityService
        .start(widget.recommendation.sessionLabel, _liveActivityState())
        .then((_) {
      // Re-sync once started: picks up rest preferences and progression
      // targets that load async, and kicks off the first thumbnail fetch.
      if (mounted) _syncLiveActivity();
    });
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final shouldClearRest = _isRunning &&
          _activeRestTimer != null &&
          _activeRestRemainingSeconds() <= 0;
      if (!_isRunning && !shouldClearRest) return;
      if (shouldClearRest) {
        // Rest is over: the phone says so in the hand as well as out loud,
        // since it is usually face-down or in a pocket by now.
        HapticFeedback.mediumImpact();
        if (!WorkoutNotificationService.instance.restSoundHandled) {
          SystemSound.play(SystemSoundType.alert);
        }
      }
      setState(() {
        if (shouldClearRest) {
          _activeRestTimer = null;
          _pausedRestRemaining = null;
        }
      });
      if (shouldClearRest) _syncWorkoutPresence(restElapsed: true);
    });
  }

  /// Notifications first; then, on an Android that has not granted exact
  /// alarms, one ask for Alarms & reminders — shown once per install, so a
  /// "Not now" is kept. The sheet explains what the switch buys, since
  /// Android's own page says nothing about Forma.
  Future<void> _requestAlertPermissions() async {
    final service = WorkoutNotificationService.instance;
    await service.requestPermission();
    if (!mounted) return;
    final ask = await service.shouldAskExactAlarms();
    if (!ask || !mounted) return;
    final allow = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => const _ConfirmSheet(
        title: 'Hear the rest chime with the screen off',
        message: 'Android only lets Forma ring on the second with its '
            'Alarms & reminders permission. Without it the chime can run '
            'late while the phone is locked or you are in another app. '
            'In Forma it always sounds on time.',
        confirmLabel: 'Allow in Settings',
        cancelLabel: 'Not now',
        confirmColor: AppColors.accentPrimary,
      ),
    );
    if (allow != true || !mounted) return;
    await service.requestExactAlarms();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    UserProfileService.bodyweightKgNotifier.removeListener(
      _onBodyweightChanged,
    );
    _listController.dispose();
    _ticker?.cancel();
    _toastTimer?.cancel();
    _draftSaveTimer?.cancel();
    _activityFlashTimer?.cancel();
    _setWakelock(false);
    for (final notifier in _liveSetNotifiers.values) {
      notifier.dispose();
    }
    WorkoutNotificationService.instance.cancelRestOver();
    _liveActivityService.onAction = null;
    _liveActivityService.end();
    super.dispose();
  }

  /// Keeps the screen on for as long as the workout is up. The plugin needs
  /// a platform channel, so it is guarded: where it is not registered (tests)
  /// the failure is ignored.
  static void _setWakelock(bool on) {
    try {
      final future = on ? WakelockPlus.enable() : WakelockPlus.disable();
      future.catchError((_) {});
    } catch (_) {
      // Not available here; the workout does not depend on it.
    }
  }

  // ── Local draft ───────────────────────────────────────────────────

  /// One key per planned workout, so yesterday's abandoned session never
  /// comes back on top of today's.
  String get _draftKey {
    final r = widget.recommendation;
    final date = r.plannedDate;
    final day = date == null
        ? 'unplanned'
        : '${date.year}-${date.month.toString().padLeft(2, '0')}-'
            '${date.day.toString().padLeft(2, '0')}';
    return 'live_workout_draft:${r.sessionType.dbValue}:$day:'
        '${r.plannedStepIndex ?? '-'}';
  }

  /// Writes the draft shortly after the latest change — edits come in
  /// bursts (typing a rep count), so they are coalesced.
  void _scheduleDraftSave() {
    _draftSaveTimer?.cancel();
    _draftSaveTimer = Timer(const Duration(milliseconds: 400), _saveDraft);
  }

  Map<String, dynamic> _draftPayload() => {
        'startedAt': _startedAt.toIso8601String(),
        'items': [
          for (final item in _sessionItems)
            {
              'exerciseId': item.exercise.id,
              'sets': [
                for (final set in _setsFor(item))
                  {
                    'number': set.number,
                    'target': set.target,
                    'weightKg': set.weightKg,
                    'previousLabel': set.previousLabel,
                    'completed': set.completed,
                    'isEdited': set.isEdited,
                    'weightEdited': set.weightEdited,
                    if (set.poorForm) 'poorForm': true,
                  },
              ],
            },
        ],
      };

  Future<void> _saveDraft() async {
    if (!mounted) return;
    // Nothing worth keeping until a set carries data: an untouched workout
    // is rebuilt from the plan anyway.
    final hasData = _sessionItems.any(
      (item) => _setsFor(item).any((set) => set.hasData),
    );
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!hasData) {
        await prefs.remove(_draftKey);
      } else {
        await prefs.setString(_draftKey, jsonEncode(_draftPayload()));
      }
    } catch (error, stackTrace) {
      debugPrint('Failed to save workout draft: $error\n$stackTrace');
    }
  }

  Future<void> _clearDraft() async {
    _draftSaveTimer?.cancel();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_draftKey);
    } catch (error, stackTrace) {
      debugPrint('Failed to clear workout draft: $error\n$stackTrace');
    }
  }

  /// Brings back an unfinished draft of this same workout, if one was left
  /// behind: the exercises in their order (added ones included, removed ones
  /// gone) and every set's values and ticks. Says so in a toast.
  Future<void> _restoreDraft() async {
    String? raw;
    try {
      raw = (await SharedPreferences.getInstance()).getString(_draftKey);
    } catch (error, stackTrace) {
      debugPrint('Failed to read workout draft: $error\n$stackTrace');
      return;
    }
    if (raw == null || !mounted) return;

    try {
      final payload = jsonDecode(raw) as Map<String, dynamic>;
      final byId = {
        for (final item in widget.recommendation.items) item.exercise.id: item,
        for (final item in _sessionItems) item.exercise.id: item,
      };
      final items = <TrainingRecommendationItem>[];
      final drafts = <String, List<_WorkoutSetDraft>>{};
      for (final entry in (payload['items'] as List).cast<Map>()) {
        final id = entry['exerciseId'] as String;
        var item = byId[id];
        if (item == null) {
          final exercise = _findExercise(id);
          if (exercise == null) continue;
          item = TrainingRecommendationItem(
            track: _trackForExercise(exercise),
            exercise: exercise,
            status: _progressMap[exercise.id] ?? ExerciseStatus.inactive,
            sourceCategory: exercise.category,
            sourceSkillCategoryId: exercise.skillCategoryId,
            wasManuallyAdded: true,
          );
        }
        items.add(item);
        drafts[id] = [
          for (final set in (entry['sets'] as List).cast<Map>())
            _WorkoutSetDraft(
              number: set['number'] as int,
              target: set['target'] as int,
              weightKg: (set['weightKg'] as num?)?.toDouble() ?? 0,
              previousLabel:
                  set['previousLabel'] as String? ?? _noPreviousLabel,
              completed: set['completed'] as bool? ?? false,
              isEdited: set['isEdited'] as bool? ?? false,
              weightEdited: set['weightEdited'] as bool? ?? false,
              poorForm: set['poorForm'] as bool? ?? false,
            ),
        ];
      }
      final hasData =
          drafts.values.any((sets) => sets.any((set) => set.hasData));
      if (items.isEmpty || !hasData || !mounted) return;

      setState(() {
        _planEdited = true;
        _sessionItems = items;
        _setDrafts = {..._setDrafts, ...drafts};
      });
      for (final item in items) {
        _liveSetNotifiers[item.exercise.id]?.value =
            _completedExerciseSets(item);
      }
      _syncLiveActivity();
      _showToast('Restored your unfinished sets');
    } catch (error, stackTrace) {
      debugPrint('Failed to restore workout draft: $error\n$stackTrace');
    }
  }

  Exercise? _findExercise(String id) {
    for (final item in widget.recommendation.items) {
      if (item.exercise.id == id) return item.exercise;
    }
    return ExerciseCatalog.findById(id);
  }

  void _onBodyweightChanged() {
    final value = UserProfileService.bodyweightKgNotifier.value;
    if (!mounted || value == null || value == _bodyweightKg) return;
    setState(() => _bodyweightKg = value);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      setState(() {});
    }
  }

  Future<void> _loadRestPreferences() async {
    final stored = await _restPreferencesService.loadRestIntervals();
    if (!mounted) return;

    setState(() {
      // A pick made before the saved ones arrived is the newer choice.
      _restSecondsByExercise = {...stored, ..._restSecondsByExercise};
    });
  }

  int _restFor(String exerciseId) =>
      WorkoutRestPreferencesService.restFor(_restSecondsByExercise, exerciseId);

  /// What each exercise was last done with. Arrives after the first frame, so
  /// any row the user has not touched yet is rebuilt with its history: the
  /// LAST column fills in and a loaded lift's kg field takes last session's
  /// weight the way reps take the prescribed target.
  /// Best-effort: the figure is a drawing choice, never a reason to fail.
  Future<void> _loadFigure() async {
    final userId = AuthService().currentUser?.id;
    if (userId == null) return;
    try {
      final gender = await OnboardingService().fetchGender(userId);
      if (mounted && gender == 'f') setState(() => _femaleFigure = true);
    } catch (_) {}
  }

  /// A hidden status band returns once the list is back at its top (a pull
  /// past the top counts).
  void _onListScrolled() {
    if (!_statusStripHidden || _listController.offset > 0) return;
    setState(() => _statusStripHidden = false);
  }

  /// Sets per muscle group for what has been ticked so far. Read off the
  /// session's own exercises, so one added mid-workout counts too.
  List<MuscleSets> _muscleSets() {
    final exercises = {
      for (final item in _sessionItems) item.exercise.id: item.exercise,
    };
    return buildWorkoutMuscleSets(
      doneSets: {
        for (final item in _sessionItems)
          item.exercise.id: _completedExerciseSets(item).length,
      },
      musclesOf: (id) {
        final exercise = exercises[id];
        if (exercise == null) return null;
        return (
          primary: exercise.primaryMuscles,
          secondary: exercise.secondaryMuscles,
        );
      },
    );
  }

  Future<void> _loadLastSessions() async {
    final userId = AuthService().currentUser?.id;
    if (userId == null) return;

    try {
      final lastSets = await _exerciseLogService.lastSetsForExercises(
        userId,
        _sessionItems.map((item) => item.exercise.id).toList(),
      );
      if (!mounted || lastSets.isEmpty) return;

      setState(() {
        _lastSets = lastSets;
        _setDrafts = {
          for (final item in _sessionItems)
            item.exercise.id:
                (_setDrafts[item.exercise.id]?.any((set) => set.hasData) ??
                        false)
                    ? _setDrafts[item.exercise.id]!
                    : _initialSetDrafts(item),
        };
      });
    } catch (error, stackTrace) {
      // The workout is still perfectly loggable without last session's
      // numbers — the LAST column simply keeps its dash.
      debugPrint('Failed to load last sessions: $error\n$stackTrace');
    }
  }

  Future<void> _loadProgressMap() async {
    final userId = AuthService().currentUser?.id;
    if (userId == null) return;

    try {
      final progress = await _progressService.fetchAll(userId);
      MasteryTargetSettings masteryTargets = MasteryTargetSettings.defaults;
      double? bodyweightKg;
      try {
        masteryTargets = (await _programStoreService.fetchProgramLogic(userId))
                ?.masteryTargets ??
            MasteryTargetSettings.defaults;
      } catch (_) {
        // Defaults are fine; targets are still coherent, just unpersonalized.
      }
      try {
        bodyweightKg = await _profileService.fetchBodyweightKg(userId);
      } catch (_) {
        // Only weighted tree shortcuts need this; the workout remains usable.
      }
      if (!mounted) return;

      setState(() {
        _progressRows = {
          for (final item in progress) item.exerciseId: item,
        };
        _progressMap = {
          for (final item in progress) item.exerciseId: item.status,
        };
        _masterySettings = masteryTargets;
        _bodyweightKg = bodyweightKg;
        // Ladder targets arrived after the initial drafts were built from
        // defaults — rebuild any exercise the user hasn't logged or edited
        // yet so the shown targets match their stored progression state.
        if (!_planEdited) {
          _setDrafts = {
            for (final item in _sessionItems)
              item.exercise.id:
                  (_setDrafts[item.exercise.id]?.any((set) => set.hasData) ??
                          false)
                      ? _setDrafts[item.exercise.id]!
                      : _initialSetDrafts(item),
          };
        }
      });
    } catch (error, stackTrace) {
      // Keep replacement usable with local fallbacks if progress can't load.
      debugPrint('Failed to load exercise progress: $error\n$stackTrace');
    }
  }

  // ── Session clock ─────────────────────────────────────────────────

  String _formatElapsed() {
    final elapsed = _elapsedDuration();
    final hours = elapsed.inHours;
    final minutes = elapsed.inMinutes.remainder(60);
    final seconds = elapsed.inSeconds.remainder(60);

    String twoDigits(int value) => value.toString().padLeft(2, '0');

    if (hours > 0) {
      return '${twoDigits(hours)}:${twoDigits(minutes)}:${twoDigits(seconds)}';
    }

    return '${elapsed.inMinutes}:${twoDigits(seconds)}';
  }

  Duration _elapsedDuration() {
    final end = _isRunning ? DateTime.now() : (_pausedAt ?? DateTime.now());
    return end.difference(_startedAt) - _pausedDuration;
  }

  int _activeRestRemainingSeconds() {
    final activeRestTimer = _activeRestTimer;
    if (activeRestTimer == null) return 0;
    if (!_isRunning && _pausedRestRemaining != null) {
      return _pausedRestRemaining!.inSeconds;
    }

    final remainingMs =
        activeRestTimer.endsAt.difference(DateTime.now()).inMilliseconds;
    if (remainingMs <= 0) return 0;
    return (remainingMs + 999) ~/ 1000;
  }

  bool get _hasActiveRestTimer =>
      _activeRestTimer != null && _activeRestRemainingSeconds() > 0;

  /// How much of the rest is left, 0–1, for the bar's own progress track.
  double _restProgress() {
    final timer = _activeRestTimer;
    if (timer == null || timer.totalSeconds <= 0) return 0;
    final fraction = _activeRestRemainingSeconds() / timer.totalSeconds;
    return fraction.clamp(0.0, 1.0);
  }

  /// Adds or takes back [deltaSeconds] of rest. Taking back more than is left
  /// ends the rest rather than running it negative — the point of −15 with
  /// ten seconds on the clock is to get on with the set.
  void _adjustRestTimer(int deltaSeconds) {
    final timer = _activeRestTimer;
    if (timer == null) return;

    final remaining = _activeRestRemainingSeconds() + deltaSeconds;
    if (remaining <= 0) {
      _clearActiveRestTimer();
      return;
    }

    // The total has to cover what is left, or the track would read past full.
    final total = timer.totalSeconds + deltaSeconds;
    setState(() {
      _activeRestTimer = timer.copyWith(
        endsAt: DateTime.now().add(Duration(seconds: remaining)),
        totalSeconds: total < remaining ? remaining : total,
      );
      if (_pausedRestRemaining != null) {
        _pausedRestRemaining = Duration(seconds: remaining);
      }
    });
    _syncWorkoutPresence();
  }

  int get _totalSetCount => _sessionItems.fold(
        0,
        (sum, item) => sum + _setsFor(item).length,
      );

  int get _completedSetCount => _sessionItems.fold(
        0,
        (sum, item) =>
            sum + _setsFor(item).where((set) => set.completed).length,
      );

  String _formatSessionSubtitle() {
    final startedAt = _devClockService.now().subtract(_elapsedDuration());
    return FormaDates.weekdayMonthDay(context, startedAt);
  }

  // ── Set drafts ────────────────────────────────────────────────────

  /// Prescribed target for an item: the progression ladder target (stored
  /// state, else 3 × 6 / 3 × 10s, clamped to the live mastery target) for
  /// progression items, and for an accessory the catalog formula — or where
  /// auto progression has carried it, when Forma is managing it.
  ExerciseTarget _prescribedTargetFor(TrainingRecommendationItem item) {
    if (item.hasProgressionContext) {
      return ExerciseProgressionService.currentTargetForExercise(
        item.exercise,
        progress: _progressRows[item.exercise.id],
        masterySettings: _masterySettings,
      );
    }
    if (_autoProgressed(item)) {
      return ExerciseProgressionService.accessoryTargetFor(
        item.exercise,
        progress: _progressRows[item.exercise.id],
      );
    }
    return ExerciseTarget(
      sets: ExerciseProgressionService.setCountForExercise(item.exercise),
      value: ExerciseProgressionService.targetValueForExercise(item.exercise),
    );
  }

  /// Whether Forma is managing this accessory's reps and weight.
  bool _autoProgressed(TrainingRecommendationItem item) {
    return !item.hasProgressionContext &&
        ExerciseProgressionService.autoProgressionEnabled(
          item.exercise,
          progress: _progressRows[item.exercise.id],
        );
  }

  /// Last session's set at [index], or null once this session has more sets
  /// than that one logged: the LAST column says what that set was, and a set
  /// left undone last time was nothing.
  ExerciseSet? _lastSetFor(TrainingRecommendationItem item, int index) =>
      lastSessionSetAt(_lastSets[item.exercise.id], index);

  List<_WorkoutSetDraft> _initialSetDrafts(TrainingRecommendationItem item) {
    final target = _prescribedTargetFor(item);
    // A managed accessory opens on the weight Forma set for it — the point of
    // auto progression is that the step it took is what shows up next time,
    // rather than last session's weight.
    final managedWeight = _autoProgressed(item) ? target.weightKg : null;
    // The set count the user last saved for this exercise on this day wins;
    // reps still come from where they are on the progression.
    return List.generate(
      item.plannedSets ?? target.sets,
      (index) {
        final last = _lastSetFor(item, index);
        // A set past the ones logged last time still opens on the load that
        // session finished on, rather than dropping back to nothing.
        final lastWeightKg =
            last?.weightKg ?? _lastSets[item.exercise.id]?.lastOrNull?.weightKg;
        // A rung with a weight formula opens on the load the rung asks for —
        // history may be a lighter sibling rung of the same movement, and a
        // ladder's whole point is the heavier bar. Everything else opens on
        // last session's load.
        final weightKg = item.exercise.weightFormula != null
            ? _goalWeightFor(item) ?? lastWeightKg
            : lastWeightKg ?? _goalWeightFor(item);
        return _WorkoutSetDraft(
          number: index + 1,
          target: target.value,
          weightKg:
              item.exercise.isWeighted ? (managedWeight ?? weightKg ?? 0) : 0,
          previousLabel: previousSetLabel(item.exercise, last),
        );
      },
    );
  }

  double? _goalWeightFor(TrainingRecommendationItem item) {
    final stored = _progressRows[item.exercise.id]?.currentTargetWeightKg;
    if (stored != null) return stored;
    if (!item.exercise.isWeighted) return null;
    // An accessory the program added opens on its stated weight; a rung
    // opens on what its formula asks for.
    return ExerciseProgressionService.accessoryOpeningWeightKg(item.exercise) ??
        ExerciseProgressionService.requiredExternalWeightKg(
          item.exercise,
          _bodyweightKg,
        );
  }

  List<_WorkoutSetDraft> _setsFor(TrainingRecommendationItem item) {
    return _setDrafts[item.exercise.id] ?? _initialSetDrafts(item);
  }

  List<ExerciseSet> _completedExerciseSets(
    TrainingRecommendationItem item,
  ) {
    final isTimed = _isTimedExercise(item.exercise);
    return [
      for (final set in _setsFor(item))
        if (set.completed && set.target > 0)
          ExerciseSet(
            reps: isTimed ? 0 : set.target,
            durationSeconds: isTimed ? set.target : 0,
            weightKg: item.exercise.isWeighted ? set.weightKg : 0,
            poorForm: set.poorForm,
          ),
    ];
  }

  ValueNotifier<List<ExerciseSet>> _liveSetsNotifierFor(
    TrainingRecommendationItem item,
  ) {
    return _liveSetNotifiers.putIfAbsent(
      item.exercise.id,
      () => ValueNotifier(_completedExerciseSets(item)),
    );
  }

  void _replaceSets(
    TrainingRecommendationItem item,
    List<_WorkoutSetDraft> sets,
  ) {
    setState(() {
      _setDrafts = {
        ..._setDrafts,
        item.exercise.id: sets,
      };
    });
    final liveNotifier = _liveSetNotifiers[item.exercise.id];
    if (liveNotifier != null) {
      liveNotifier.value = _completedExerciseSets(item);
    }
    // Every set edit funnels through here, so the Live Activity's set count
    // and rep goal stay honest without per-call-site plumbing — and the
    // local draft is written from the same spot.
    _syncLiveActivity();
    _scheduleDraftSave();
  }

  void _toggleSessionRunning() {
    setState(() {
      if (_isRunning) {
        _pausedAt = DateTime.now();
        if (_activeRestTimer != null) {
          _pausedRestRemaining =
              Duration(seconds: _activeRestRemainingSeconds());
        }
        _isRunning = false;
        return;
      }

      if (_pausedAt != null) {
        _pausedDuration += DateTime.now().difference(_pausedAt!);
      }
      if (_activeRestTimer != null && _pausedRestRemaining != null) {
        _activeRestTimer = _activeRestTimer!.copyWith(
          endsAt: DateTime.now().add(_pausedRestRemaining!),
        );
        _pausedRestRemaining = null;
      }
      _pausedAt = null;
      _isRunning = true;
    });
    _syncWorkoutPresence();
  }

  void _toggleSet(TrainingRecommendationItem item, int number) {
    // Ticking a set is the end of typing it: drop the keyboard so the row you
    // just logged is visible instead of sitting behind it.
    FocusManager.instance.primaryFocus?.unfocus();

    final currentSet = _setsFor(item).firstWhere((set) => set.number == number);
    final shouldComplete = !currentSet.completed;

    // A set landing is the one moment in a workout worth feeling — you are
    // often not looking at the phone when you tick it.
    if (shouldComplete) HapticFeedback.lightImpact();

    // A logged set with a load the user typed becomes the working weight:
    // every set still waiting inherits it as its placeholder, so the latest
    // logged weight always leads. Typed loads are never overwritten.
    final propagateWeight = shouldComplete &&
            item.exercise.isWeighted &&
            currentSet.weightEdited &&
            currentSet.weightKg > 0
        ? currentSet.weightKg
        : null;
    final sets = _setsFor(item).map(
      (set) {
        if (set.number == number) {
          // A set logged again starts over as good form.
          return set.copyWith(completed: shouldComplete, poorForm: false);
        }
        if (propagateWeight != null && !set.completed && !set.weightEdited) {
          return set.copyWith(weightKg: propagateWeight);
        }
        return set;
      },
    ).toList();

    if (shouldComplete) _lastLoggedExerciseId = item.exercise.id;
    _replaceSets(item, sets);
    if (shouldComplete) {
      _startRestTimer(item);
    } else if (_activeRestTimer?.exerciseId == item.exercise.id) {
      _clearActiveRestTimer();
    }
  }

  /// Press and hold on a set's tick asks how the form was. A set not logged
  /// yet is logged with the answer; a logged one only changes its mark. The
  /// set is saved either way: poor form just keeps it out of what moves a
  /// target up.
  void _setSetForm(
    TrainingRecommendationItem item,
    int number, {
    required bool poorForm,
  }) {
    final current = _setsFor(item).firstWhere((set) => set.number == number);
    if (!current.completed) _toggleSet(item, number);
    _replaceSets(item, [
      for (final set in _setsFor(item))
        set.number == number ? set.copyWith(poorForm: poorForm) : set,
    ]);
    if (_showPoorFormHint) {
      setState(() => _showPoorFormHint = false);
      unawaited(_poorFormHintService.markUsed());
    }
  }

  /// Opens the full-screen hold timer for a timed set and, if the user logs
  /// from it, records the held seconds and ticks the set — which starts
  /// rest, the way ticking any set does.
  Future<void> _startHold(TrainingRecommendationItem item, int number) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final sets = _setsFor(item);
    final set = sets.firstWhere((set) => set.number == number);
    final seconds = await Navigator.of(context, rootNavigator: true).push<int>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => HoldTimerView(
          exerciseName: item.exercise.name,
          setNumber: number,
          totalSets: sets.length,
          goalSeconds: set.target,
        ),
      ),
    );
    if (seconds == null || !mounted) return;
    _setSetValue(item, number, seconds);
    final current = _setsFor(item).firstWhere((set) => set.number == number);
    if (!current.completed) _toggleSet(item, number);
  }

  /// Reps fields report focus so the "hide keyboard" button can appear only
  /// while one is being edited. Counting avoids a flicker when focus jumps
  /// straight from one field to another.
  void _onRepFocusChanged(bool focused) {
    setState(() {
      _repFocusCount =
          focused ? _repFocusCount + 1 : (_repFocusCount - 1).clamp(0, 999);
    });
  }

  /// Applies a reps (or seconds, for timed exercises) value typed inline on
  /// a set row. Marks the set edited so it counts toward the logged session.
  void _setSetValue(
    TrainingRecommendationItem item,
    int number,
    int value,
  ) {
    final isTimed = _isTimedExercise(item.exercise);
    final clamped = value.clamp(0, isTimed ? 3600 : 999);

    final sets = _setsFor(item)
        .map(
          (set) => set.number == number
              ? set.copyWith(target: clamped, isEdited: true)
              : set,
        )
        .toList();

    _replaceSets(item, sets);
  }

  /// Applies a load typed into a set's kg field. Only the weight is marked
  /// edited — the reps cell keeps its placeholder until reps are typed or
  /// the set is checked off.
  void _setSetWeight(
    TrainingRecommendationItem item,
    int number,
    double weightKg,
  ) {
    final clamped = weightKg.clamp(0.0, 999.0);

    final sets = _setsFor(item)
        .map(
          (set) => set.number == number
              ? set.copyWith(weightKg: clamped, weightEdited: true)
              : set,
        )
        .toList();

    _replaceSets(item, sets);
  }

  void _addSet(TrainingRecommendationItem item) {
    final sets = _setsFor(item);
    final target =
        sets.isEmpty ? _prescribedTargetFor(item).value : sets.last.target;

    _planEdited = true;
    _replaceSets(
      item,
      [
        ...sets,
        _WorkoutSetDraft(
          number: sets.length + 1,
          target: target,
          // A set added mid-workout keeps the load you are already lifting.
          weightKg: sets.isEmpty ? 0 : sets.last.weightKg,
          previousLabel: previousSetLabel(
            item.exercise,
            _lastSetFor(item, sets.length),
          ),
        ),
      ],
    );
  }

  void _removeSet(TrainingRecommendationItem item, int number) {
    final sets = _setsFor(item);
    if (sets.length <= 1) return;

    final removedIndex = sets.indexWhere((set) => set.number == number);
    if (removedIndex < 0) return;
    final removed = sets[removedIndex];
    final remaining = sets.where((set) => set.number != number).toList();
    _planEdited = true;
    _replaceSets(
      item,
      [
        for (var index = 0; index < remaining.length; index++)
          remaining[index].copyWith(number: index + 1),
      ],
    );
    if (_activeRestTimer?.exerciseId == item.exercise.id && removed.completed) {
      // The set that started this rest is gone.
      _clearActiveRestTimer();
    }
  }

  // ── Session roster ────────────────────────────────────────────────

  void _replaceSessionItems(List<TrainingRecommendationItem> items) {
    setState(() {
      _sessionItems = items;
    });
    _syncLiveActivity();
    _scheduleDraftSave();
  }

  void _addExerciseToSession(Exercise exercise) {
    final nextItem = TrainingRecommendationItem(
      track: _trackForExercise(exercise),
      exercise: exercise,
      status: _progressMap[exercise.id] ?? ExerciseStatus.inactive,
      sourceCategory: exercise.category,
      sourceSkillCategoryId: exercise.skillCategoryId,
      wasManuallyAdded: true,
    );

    _planEdited = true;
    setState(() {
      _sessionItems = [..._sessionItems, nextItem];
      _setDrafts = {
        ..._setDrafts,
        nextItem.exercise.id:
            _setDrafts[nextItem.exercise.id] ?? _initialSetDrafts(nextItem),
      };
    });
    _syncLiveActivity();
    _scheduleDraftSave();
    _showToast('${exercise.name} added');
  }

  void _removeExerciseFromSession(TrainingRecommendationItem item) {
    final index =
        _sessionItems.indexWhere((it) => it.exercise.id == item.exercise.id);
    if (index < 0) return;
    _planEdited = true;
    _replaceSessionItems(
      _sessionItems
          .where((candidate) => candidate.exercise.id != item.exercise.id)
          .toList(),
    );
    if (_activeRestTimer?.exerciseId == item.exercise.id) {
      _clearActiveRestTimer();
    }
    _showToast('${item.exercise.name} removed');
  }

  void _replaceItemInSession(
    TrainingRecommendationItem currentItem,
    TrainingRecommendationItem nextItem,
  ) {
    final replacementId = nextItem.exercise.id;

    _planEdited = true;
    setState(() {
      _sessionItems = [
        for (final item in _sessionItems)
          if (item.exercise.id == currentItem.exercise.id) nextItem else item,
      ];
      _setDrafts = {
        ..._setDrafts,
        replacementId: _setDrafts[replacementId] ?? _initialSetDrafts(nextItem),
      };
      if (_activeRestTimer?.exerciseId == currentItem.exercise.id) {
        _activeRestTimer = null;
        _pausedRestRemaining = null;
      }
    });
    _syncWorkoutPresence();
    _scheduleDraftSave();
  }

  void _replaceExerciseInSession(
    TrainingRecommendationItem currentItem,
    Exercise replacement,
  ) {
    final nextItem = TrainingRecommendationItem(
      track: _trackForExercise(replacement),
      exercise: replacement,
      status: currentItem.status,
      sourceCategory: replacement.category,
      sourceSkillCategoryId: replacement.skillCategoryId,
      wasManuallyAdded: true,
    );

    _replaceItemInSession(currentItem, nextItem);
  }

  void _applyReorderedItems(List<TrainingRecommendationItem> reordered) {
    _planEdited = true;
    _replaceSessionItems(reordered);
  }

  // ── Rest timer ────────────────────────────────────────────────────

  void _startRestTimer(TrainingRecommendationItem item) {
    final restSeconds = _restFor(item.exercise.id);
    if (restSeconds <= 0) return;

    setState(() {
      _activeRestTimer = _ActiveRestTimer(
        exerciseId: item.exercise.id,
        endsAt: DateTime.now().add(Duration(seconds: restSeconds)),
        totalSeconds: restSeconds,
      );
      _pausedRestRemaining = null;
    });
    _syncWorkoutPresence();
  }

  void _clearActiveRestTimer() {
    setState(() {
      _activeRestTimer = null;
      _pausedRestRemaining = null;
    });
    _syncWorkoutPresence();
  }

  /// Everything the phone shows about this workout outside the app — the
  /// scheduled rest-over notification and the Live Activity — refreshed
  /// together after any state change that affects either.
  void _syncWorkoutPresence({bool restElapsed = false}) {
    _syncRestNotification(restElapsed: restElapsed);
    _syncLiveActivity();
  }

  /// Keeps the scheduled rest-over notification in step with the rest timer:
  /// one pending notification while rest is running, none otherwise. Uses a
  /// fixed id, so rescheduling simply replaces the previous one. Rest that
  /// ran its course ([restElapsed]) lets the notification sound rather than
  /// cancelling it; anything else that ends rest early cancels.
  void _syncRestNotification({bool restElapsed = false}) {
    final timer = _activeRestTimer;
    if (_isRunning && timer != null && _activeRestRemainingSeconds() > 0) {
      WorkoutNotificationService.instance.scheduleRestOver(
        endsAt: timer.endsAt,
      );
    } else if (restElapsed) {
      WorkoutNotificationService.instance.restElapsed();
    } else {
      WorkoutNotificationService.instance.cancelRestOver();
    }
  }

  // ── Live Activity ─────────────────────────────────────────────────

  void _syncLiveActivity() {
    _liveActivityService.update(_liveActivityState());
  }

  /// The exercise the Live Activity is about; see [activityExerciseIndex].
  TrainingRecommendationItem? _currentItemForActivity() {
    final lastLoggedId = _lastLoggedExerciseId;
    final index = activityExerciseIndex(
      hasOpenSet: [
        for (final item in _sessionItems)
          _setsFor(item).any((set) => !set.completed),
      ],
      lastLoggedIndex: lastLoggedId == null
          ? null
          : _sessionItems.indexWhere((it) => it.exercise.id == lastLoggedId),
    );
    return index == null ? null : _sessionItems[index];
  }

  LiveWorkoutActivityState _liveActivityState() {
    final item = _currentItemForActivity();
    final sets = item == null ? const <_WorkoutSetDraft>[] : _setsFor(item);
    _WorkoutSetDraft? openSet;
    for (final set in sets) {
      if (!set.completed) {
        openSet = set;
        break;
      }
    }
    final setNumber = openSet?.number ?? (sets.isEmpty ? 1 : sets.length);
    final target = openSet?.target ?? (sets.isEmpty ? 0 : sets.last.target);
    final isTimed = item != null && _isTimedExercise(item.exercise);

    // Every set of every exercise ticked: the activity has nothing left to
    // ask for and says so, whatever rest timer may still be running.
    final allDone = _sessionItems.isNotEmpty &&
        _sessionItems.every(
          (item) => _setsFor(item).every((set) => set.completed),
        );

    // While paused the rest countdown cannot tick honestly on the lock
    // screen, so rest is simply not shown until the session resumes.
    final restTimer = _activeRestTimer;
    final resting = _isRunning && _hasActiveRestTimer;

    // A set just ticked from the lock screen holds the activity on that
    // set, check filled, until the flash timer moves it on — no rest, no
    // next set yet, so the tap is seen to land before anything changes.
    final flash = _activityFlash;
    if (flash != null) {
      return LiveWorkoutActivityState(
        exerciseName: flash.exerciseName,
        setNumber: flash.setNumber,
        totalSets: flash.totalSets,
        repGoalLabel: flash.repGoalLabel,
        workoutStartedAt: DateTime.now().subtract(_elapsedDuration()),
        isPaused: !_isRunning,
        pausedElapsedLabel: _isRunning ? null : _formatElapsed(),
        setJustCompleted: true,
      );
    }

    return LiveWorkoutActivityState(
      exerciseName: allDone
          ? widget.recommendation.sessionLabel
          : item?.exercise.name ?? widget.recommendation.sessionLabel,
      allSetsCompleted: allDone,
      setNumber: setNumber,
      totalSets: sets.length,
      repGoalLabel: isTimed ? '${target}s' : '$target reps',
      workoutStartedAt: DateTime.now().subtract(_elapsedDuration()),
      isPaused: !_isRunning,
      pausedElapsedLabel: _isRunning ? null : _formatElapsed(),
      restStartedAt: resting
          ? restTimer!.endsAt
              .subtract(Duration(seconds: restTimer.totalSeconds))
          : null,
      restEndsAt: resting ? restTimer!.endsAt : null,
    );
  }

  /// Ticks the set the activity is showing, and flashes it green there for
  /// a second before the activity moves on to rest or the next set.
  void _completeSetFromActivity() {
    final item = _currentItemForActivity();
    if (item == null) return;
    final sets = _setsFor(item);
    _WorkoutSetDraft? openSet;
    for (final set in sets) {
      if (!set.completed) {
        openSet = set;
        break;
      }
    }
    if (openSet == null) return;

    final isTimed = _isTimedExercise(item.exercise);
    _activityFlash = (
      exerciseName: item.exercise.name,
      setNumber: openSet.number,
      totalSets: sets.length,
      repGoalLabel: isTimed ? '${openSet.target}s' : '${openSet.target} reps',
    );
    // _toggleSet syncs the activity through _replaceSets, so the flash is
    // what that sync sends.
    _toggleSet(item, openSet.number);

    _activityFlashTimer?.cancel();
    _activityFlashTimer = Timer(const Duration(seconds: 1), () {
      _activityFlash = null;
      if (mounted) _syncLiveActivity();
    });
  }

  void _handleLiveActivityAction(String action) {
    if (!mounted) return;
    switch (action) {
      case 'completeSet':
        _completeSetFromActivity();
      case 'restPlus10':
        _adjustRestTimer(10);
      case 'restMinus10':
        _adjustRestTimer(-10);
      case 'skipRest':
        _clearActiveRestTimer();
    }
  }

  Future<void> _pickRestInterval(TrainingRecommendationItem item) async {
    final selected = await showModalBottomSheet<int>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) => _RestPickerSheet(
        exerciseName: item.exercise.name,
        currentValue: _restFor(item.exercise.id),
      ),
    );

    if (selected == null || !mounted) return;

    setState(() {
      _restSecondsByExercise = {
        ..._restSecondsByExercise,
        item.exercise.id: selected,
      };
      if (selected <= 0 && _activeRestTimer?.exerciseId == item.exercise.id) {
        _activeRestTimer = null;
        _pausedRestRemaining = null;
      }
    });
    _syncWorkoutPresence();
    // Persist the rest duration for this exercise right away — it sticks
    // regardless of whether the workout is ever saved, and it never marks the
    // session as plan-edited, so it won't trigger the "update your plan" prompt.
    await _restPreferencesService.saveRestInterval(item.exercise.id, selected);
  }

  // ── Toast ─────────────────────────────────────────────────────────

  void _showToast(String message) {
    _toastTimer?.cancel();
    setState(() => _toast = message);
    _toastTimer = Timer(const Duration(milliseconds: 2600), () {
      if (!mounted) return;
      setState(() => _toast = null);
    });
  }

  // ── Finish flow ───────────────────────────────────────────────────

  CompletedWorkout _buildCompletedWorkout() {
    final exercises = <CompletedWorkoutExercise>[];

    for (final item in _sessionItems) {
      final isTimed = _isTimedExercise(item.exercise);
      final completedSets = _setsFor(item)
          .where((set) => set.completed && set.target > 0)
          .map(
            (set) => CompletedWorkoutSet(
              number: set.number,
              value: set.target,
              isTimed: isTimed,
              weightKg: item.exercise.isWeighted ? set.weightKg : 0,
              poorForm: set.poorForm,
            ),
          )
          .toList();

      if (completedSets.isEmpty) continue;

      final prescribed = _prescribedTargetFor(item);
      exercises.add(
        CompletedWorkoutExercise(
          item: item,
          sets: completedSets,
          targetSets: prescribed.sets,
          targetValue: prescribed.value,
        ),
      );
    }

    return CompletedWorkout(
      sessionLabel: widget.recommendation.sessionLabel,
      sessionType: widget.recommendation.sessionType,
      startedAt: _devClockService.now().subtract(_elapsedDuration()),
      finishedAt: _devClockService.now(),
      exercises: exercises,
      plannedDate: widget.recommendation.plannedDate,
      plannedStepIndex: widget.recommendation.plannedStepIndex,
      affectsSchedule: widget.recommendation.affectsSchedule,
      analyticsId: _analyticsWorkoutId,
    );
  }

  Future<void> _finishWorkout() async {
    final workout = _buildCompletedWorkout();

    if (workout.exercises.isEmpty) {
      await _showNoDataSheet();
      return;
    }

    final save = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _FinishWorkoutSheet(
        title: widget.recommendation.sessionLabel,
        dateLabel: _formatSessionSubtitle(),
        completedSets: _completedSetCount,
        totalSets: _totalSetCount,
      ),
    );
    if (save != true || !mounted) return;

    // The workout is over as far as the lock screen is concerned.
    _liveActivityService.end();
    WorkoutNotificationService.instance.cancelRestOver();

    // The draft goes the moment the session is saved (the finish screen
    // raises the signal); a failed save pops back here with it intact.
    workoutSavedSignal.addListener(_onWorkoutSaved);
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FinishedWorkoutView(workout: workout),
      ),
    );
    workoutSavedSignal.removeListener(_onWorkoutSaved);
  }

  void _onWorkoutSaved() {
    workoutSavedSignal.removeListener(_onWorkoutSaved);
    _clearDraft();
  }

  Future<void> _showNoDataSheet() async {
    final discard = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => const _ConfirmSheet(
        title: 'No sets logged yet',
        message: 'Log at least one set before finishing, '
            'or discard this workout.',
        confirmLabel: 'Discard workout',
        cancelLabel: 'Keep training',
      ),
    );
    if (discard != true || !mounted) return;
    _abandonWorkout(reason: 'no_sets_logged');
  }

  /// The user chose to discard: report the same picture `workout_finished`
  /// would have, so a session that ended early is measured against one that
  /// was completed — then leave the live screen for good.
  void _abandonWorkout({required String reason}) {
    AnalyticsService.capture('workout_abandoned', properties: {
      ...workoutOutcomeProperties(_buildCompletedWorkout()),
      'reason': reason,
    });
    // Discarding is a choice: the draft goes with the workout.
    _clearDraft();
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _confirmLeaveWorkout() async {
    final discard = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => const _ConfirmSheet(
        title: 'Leave workout?',
        message: 'This session isn’t saved yet — leaving now discards '
            'everything you logged.',
        confirmLabel: 'Discard workout',
        cancelLabel: 'Keep training',
      ),
    );
    if (discard != true || !mounted) return;
    _abandonWorkout(reason: 'left_workout');
  }

  // ── Exercise actions ──────────────────────────────────────────────

  void _openExerciseDetail(TrainingRecommendationItem item) {
    openExerciseDetailView<void>(
      context,
      exercise: item.exercise,
      skillCategoryId: item.sourceSkillCategoryId,
      liveSetsListenable: _liveSetsNotifierFor(item),
      liveSessionStartedAt: _startedAt,
    );
  }

  Future<void> _openExerciseTrends(TrainingRecommendationItem item) async {
    await openExerciseDetailView<void>(
      context,
      exercise: item.exercise,
      skillCategoryId: item.sourceSkillCategoryId,
      initialTab: ExerciseDetailTab.trends,
      liveSetsListenable: _liveSetsNotifierFor(item),
      liveSessionStartedAt: _startedAt,
    );
  }

  /// The exercise's tree, opened on the exercise and only to look at: where
  /// it sits, what came before it and what comes next. Changing what is
  /// trained stays with the Program tab, out of a workout in progress.
  Future<void> _openSkillTree(TrainingRecommendationItem item) async {
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(
        builder: (_) => ProgramSkillWheelView(
          initialCategoryId: item.sourceSkillCategoryId,
          initialExerciseId: item.exercise.id,
          isolatedTree: true,
          readOnly: true,
          source: 'live_workout',
        ),
      ),
    );
  }

  /// One list, in the order the workout runs — the same single-section page
  /// the program's workout editor uses, so a day reorders the same way in
  /// both places.
  Future<void> _openReorderExercises() async {
    if (_sessionItems.length < 2) return;

    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ReorderExercisesPage(
          sections: [
            ReorderExercisesSection(
              entries: [
                for (final item in _sessionItems)
                  ReorderExerciseEntry(
                    id: item.exercise.id,
                    name: item.exercise.name,
                    icon: programPatternIcon(item.exercise.category),
                  ),
              ],
            ),
          ],
          // Applied as each drag lands; there is no save step.
          onChanged: (order) {
            if (!mounted || order.isEmpty) return;
            final byId = {
              for (final item in _sessionItems) item.exercise.id: item,
            };
            _applyReorderedItems([
              for (final id in order.first)
                if (byId[id] != null) byId[id]!,
            ]);
          },
        ),
      ),
    );
  }

  /// Replacing goes straight to the search — the same page adding uses, and
  /// the same one the program editor and the library open. There is no
  /// progression-or-exercise question first: the results already mark the
  /// steps that continue a path you're on.
  Future<void> _openReplaceExercise(TrainingRecommendationItem item) async {
    final replacement = await Navigator.of(context).push<List<Exercise>>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ExercisePickerView(
          excludedIds: {item.exercise.id},
          progressMap: _progressMap,
          singlePick: true,
          title: 'Switch exercise',
          subtitle: 'Replaces ${item.exercise.name}',
        ),
      ),
    );
    if (replacement == null || replacement.isEmpty || !mounted) return;
    _replaceExerciseInSession(item, replacement.first);
  }

  Future<void> _openAddExercise() async {
    final existingIds = _sessionItems.map((item) => item.exercise.id).toSet();
    final picked = await Navigator.of(context).push<List<Exercise>>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ExercisePickerView(
          excludedIds: existingIds,
          progressMap: _progressMap,
          subtitle: 'Added to the end of today’s session',
        ),
      ),
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    for (final exercise in picked) {
      _addExerciseToSession(exercise);
    }
    // Each add toasts its own name; a multi-pick would only leave the last
    // one standing, so say how many landed instead.
    if (picked.length > 1) {
      _showToast('${picked.length} exercises added');
    }
  }

  Future<void> _openExerciseActions(TrainingRecommendationItem item) async {
    final canReorder = _sessionItems.length > 1;
    final action = await showModalBottomSheet<_ExerciseAction>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ExerciseMenuSheet(
        item: item,
        targetLabel: _targetSummary(item),
        canReorder: canReorder,
        // Only a step of a tree has a tree to show; a library exercise
        // shares a movement's id without being on it.
        inSkillTree:
            item.sourceSkillCategoryId.isNotEmpty && !item.exercise.isLibrary,
      ),
    );

    if (!mounted || action == null) return;

    switch (action) {
      case _ExerciseAction.howToPerform:
        _openExerciseDetail(item);
        break;
      case _ExerciseAction.trends:
        await _openExerciseTrends(item);
        break;
      case _ExerciseAction.viewInSkillTree:
        await _openSkillTree(item);
        break;
      case _ExerciseAction.reorderExercises:
        await _openReorderExercises();
        break;
      case _ExerciseAction.replaceExercise:
        await _openReplaceExercise(item);
        break;
      case _ExerciseAction.removeExercise:
        _removeExerciseFromSession(item);
        break;
    }
  }

  String _targetSummary(TrainingRecommendationItem item) {
    final sets = _setsFor(item);
    if (sets.isEmpty) return item.track.label;
    final isTimed = _isTimedExercise(item.exercise);
    final value = sets.first.target;
    final valueLabel = isTimed ? '${value}s hold' : '$value reps';
    final weightLabel = ExerciseProgressionService.weightLabelFor(
      _progressRows[item.exercise.id],
    );
    final target = '${sets.length} × $valueLabel'
        '${weightLabel == null ? '' : ' @ $weightLabel'}';
    return '${item.track.label} · $target';
  }

  // ── Build ─────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final bottomSafePadding = MediaQuery.viewPaddingOf(context).bottom;
    final restRemaining = _activeRestRemainingSeconds();
    final muscleSets = _muscleSets();

    // The session isn't saved until the user finishes, so an iOS edge-swipe
    // or Android back must not silently drop it. Intercept the pop and route
    // to the same leave confirmation as the header's collapse button.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _confirmLeaveWorkout();
      },
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: SafeArea(
          bottom: false,
          child: Stack(
            children: [
              Column(
                children: [
                  _WorkoutHeader(
                    title: widget.recommendation.sessionLabel,
                    progress: _totalSetCount == 0
                        ? 0
                        : _completedSetCount / _totalSetCount,
                    onFinish: _finishWorkout,
                    onCollapse: _confirmLeaveWorkout,
                    below: _statusStripHidden
                        ? null
                        : WorkoutStatusStrip(
                            elapsed: _formatElapsed(),
                            isRunning: _isRunning,
                            levels: {
                              for (final row in muscleSets)
                                row.muscle: row.level,
                            },
                            female: _femaleFigure,
                            onToggleRunning: _toggleSessionRunning,
                            onOpenMuscles: () => showWorkoutMusclesSheet(
                              context,
                              rows: muscleSets,
                              female: _femaleFigure,
                            ),
                            onHide: () =>
                                setState(() => _statusStripHidden = true),
                          ),
                  ),
                  Expanded(
                    child: ListView(
                      controller: _listController,
                      padding: EdgeInsets.fromLTRB(
                        _workoutSidePadding,
                        0,
                        _workoutSidePadding,
                        _hasActiveRestTimer
                            ? _restBarHeight + 24 + bottomSafePadding
                            : 40,
                      ),
                      children: [
                        if (_sessionItems.isEmpty)
                          _EmptyWorkoutState(onAddExercise: _openAddExercise)
                        else
                          // The workout runs the day in the order the program
                          // plans it. No section headings either: the sets
                          // under each name already separate one exercise from
                          // the next, and grouping them said nothing you act
                          // on — it only moved exercises away from their slot.
                          for (var i = 0; i < _sessionItems.length; i++) ...[
                            if (i > 0)
                              const Padding(
                                // Add set's 44pt line already leaves 10pt
                                // under its text.
                                padding: EdgeInsets.only(top: 16),
                                child: Divider(
                                  height: 1,
                                  thickness: 1,
                                  color: AppColors.divider,
                                ),
                              ),
                            const SizedBox(height: 24),
                            _WorkoutExerciseCard(
                              key: ValueKey(_sessionItems[i].exercise.id),
                              item: _sessionItems[i],
                              sets: _setsFor(_sessionItems[i]),
                              isTimed:
                                  _isTimedExercise(_sessionItems[i].exercise),
                              // A goal wherever there is a ladder behind the
                              // exercise: a skill-tree step, or an accessory
                              // Forma is progressing.
                              goalValue: _sessionItems[i]
                                          .hasProgressionContext ||
                                      _autoProgressed(_sessionItems[i])
                                  ? _prescribedTargetFor(_sessionItems[i]).value
                                  : null,
                              goalWeightKg: _goalWeightFor(_sessionItems[i]),
                              restSeconds:
                                  _restFor(_sessionItems[i].exercise.id),
                              onToggleSet: (number) =>
                                  _toggleSet(_sessionItems[i], number),
                              onValueChanged: (number, value) =>
                                  _setSetValue(_sessionItems[i], number, value),
                              onWeightChanged: (number, weightKg) =>
                                  _setSetWeight(
                                _sessionItems[i],
                                number,
                                weightKg,
                              ),
                              onRemoveSet: (number) =>
                                  _removeSet(_sessionItems[i], number),
                              onSetForm: (number, poorForm) => _setSetForm(
                                _sessionItems[i],
                                number,
                                poorForm: poorForm,
                              ),
                              showPoorFormHint: _showPoorFormHint &&
                                  (_lastLoggedExerciseId ??
                                          _sessionItems.first.exercise.id) ==
                                      _sessionItems[i].exercise.id,
                              onRepFocusChanged: _onRepFocusChanged,
                              onAddSet: () => _addSet(_sessionItems[i]),
                              onRestTap: () =>
                                  _pickRestInterval(_sessionItems[i]),
                              onMenu: () =>
                                  _openExerciseActions(_sessionItems[i]),
                              onOpenDetail: () =>
                                  _openExerciseDetail(_sessionItems[i]),
                              onStartHold: (number) =>
                                  _startHold(_sessionItems[i], number),
                            ),
                          ],
                        if (_sessionItems.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          _AddExerciseButton(onTap: _openAddExercise),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              if (_hasActiveRestTimer)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _RestTimerBar(
                    label: _formatCountdownLabel(restRemaining),
                    progress: _restProgress(),
                    onAdjust: _adjustRestTimer,
                    onSkip: _clearActiveRestTimer,
                  ),
                ),
              Positioned(
                left: 20,
                right: 20,
                top: 74,
                child: IgnorePointer(
                  child: AnimatedSlide(
                    offset:
                        _toast == null ? const Offset(0, -0.3) : Offset.zero,
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOut,
                    child: AnimatedOpacity(
                      opacity: _toast == null ? 0 : 1,
                      duration: const Duration(milliseconds: 240),
                      child: Center(
                        child: _WorkoutToast(message: _toast ?? ''),
                      ),
                    ),
                  ),
                ),
              ),
              // Floats just above the keyboard while a reps field is focused.
              if (_repFocusCount > 0)
                Positioned(
                  right: 16,
                  // Clears the rest bar when one is up, rather than sitting
                  // on top of the skip button.
                  bottom: _hasActiveRestTimer
                      ? _restBarHeight + 12 + bottomSafePadding
                      : 12,
                  child: _HideKeyboardButton(
                    onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Inline, editable reps/seconds cell for a set row. Owns its controller and
/// focus node so the numeric keyboard can stay docked and the whole set list
/// stays visible while typing — and so the once-a-second workout-timer
/// rebuilds of the parent never reset the cursor or clobber what's typed.
///
/// Until the set is logged (typed into or checked off), the prescribed value
/// shows as a faded placeholder and the field is empty — so typing replaces
/// it rather than appending. Once logged, the value renders fully white.
/// The value cell of a timed set that has not been held yet: a small play
/// mark and the prescribed seconds. Tapping opens the hold timer.
class _HoldStartPill extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _HoldStartPill({super.key, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      // The pill is 32pt; its tap area is the full 44pt row height.
      child: Container(
        height: 44,
        alignment: Alignment.center,
        child: Container(
          height: 32,
          decoration: BoxDecoration(
            color: AppColors.surface2,
            borderRadius: BorderRadius.circular(9),
          ),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.play_arrow_rounded,
                size: 15,
                color: AppColors.accentPrimary,
              ),
              const SizedBox(width: 3),
              // mm:ss fits the cell at full size; the scale-down is only a
              // guard against a font that runs wider.
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: monoStyle(
                      size: 13.5,
                      letterSpacing: 0,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RepField extends StatefulWidget {
  final int value;
  final bool completed;
  final bool isEdited;

  /// The number entered meets the set's goal — it reads green, which is the
  /// "did I hit it" glance the GOAL column used to give.
  final bool reachedGoal;
  final ValueChanged<int> onChanged;
  final ValueChanged<bool> onFocusChanged;

  const _RepField({
    super.key,
    required this.value,
    required this.completed,
    required this.isEdited,
    this.reachedGoal = false,
    required this.onChanged,
    required this.onFocusChanged,
  });

  @override
  State<_RepField> createState() => _RepFieldState();
}

class _RepFieldState extends State<_RepField> {
  late final TextEditingController _controller;
  final FocusNode _focusNode = FocusNode();

  /// A logged set (edited or checked) shows a real, white value; an untouched
  /// set shows its default as a faded placeholder with an empty field.
  bool get _showsValue => widget.completed || widget.isEdited;

  String get _desiredText => _showsValue ? '${widget.value}' : '';

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: _desiredText);
    _focusNode.addListener(_onFocusChange);
  }

  @override
  void didUpdateWidget(_RepField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Reflect external changes (progression target on load, add-set copy, or
    // logging a default via the checkmark) — but never while the user types.
    if (!_focusNode.hasFocus) _syncText();
  }

  void _syncText() {
    if (_controller.text != _desiredText) {
      _controller.value = TextEditingValue(
        text: _desiredText,
        selection: TextSelection.collapsed(offset: _desiredText.length),
      );
    }
  }

  void _onFocusChange() {
    widget.onFocusChanged(_focusNode.hasFocus);
    if (_focusNode.hasFocus) {
      // Select any existing value so the first keystroke replaces it.
      _controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _controller.text.length,
      );
    } else {
      // Left blank or unlogged — fall back to the model's text.
      _syncText();
    }
  }

  void _handleChanged(String text) {
    final parsed = int.tryParse(text.trim());
    if (parsed != null) widget.onChanged(parsed);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The value you type is the loudest thing in the row on its own: no box,
    // no rule, just the number.
    return TextField(
      controller: _controller,
      focusNode: _focusNode,
      keyboardType: TextInputType.number,
      textAlign: TextAlign.center,
      onChanged: _handleChanged,
      contextMenuBuilder: _noContextMenu,
      cursorColor: AppColors.accentPrimary,
      style: monoStyle(
        size: 16,
        letterSpacing: 0,
        color: _showsValue && widget.reachedGoal
            ? AppColors.green
            : AppColors.textPrimary,
      ),
      decoration: InputDecoration(
        isDense: true,
        isCollapsed: true,
        contentPadding: EdgeInsets.zero,
        border: InputBorder.none,
        // Empty, the field whispers the goal — that is where the goal lives
        // now, rather than in a column of its own.
        hintText: '${widget.value}',
        hintStyle: monoStyle(size: 16, letterSpacing: 0),
      ),
    );
  }
}

/// The value cell of a timed set once it carries a time: mm:ss, edited the
/// way a microwave is set — digits fill in from the right, so typing 1, 3, 0
/// reads 00:01, 00:13, 01:30. The colon is drawn, never typed, and the
/// keyboard is the number pad.
class _TimeField extends StatefulWidget {
  final int seconds;
  final bool reachedGoal;
  final ValueChanged<int> onChanged;
  final ValueChanged<bool> onFocusChanged;

  const _TimeField({
    super.key,
    required this.seconds,
    this.reachedGoal = false,
    required this.onChanged,
    required this.onFocusChanged,
  });

  @override
  State<_TimeField> createState() => _TimeFieldState();
}

class _TimeFieldState extends State<_TimeField> {
  late final TextEditingController _controller;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: formatHoldTime(widget.seconds));
    _focusNode.addListener(_onFocusChange);
  }

  @override
  void didUpdateWidget(_TimeField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Reflect external changes — but never while the user types.
    if (!_focusNode.hasFocus) _syncText();
  }

  void _syncText() {
    final text = formatHoldTime(widget.seconds);
    if (_controller.text != text) {
      _controller.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
  }

  void _onFocusChange() {
    widget.onFocusChanged(_focusNode.hasFocus);
    if (_focusNode.hasFocus) {
      // Everything selected, so the first digit starts a fresh time and the
      // ones after it fill in from the right.
      _controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _controller.text.length,
      );
    } else {
      _syncText();
    }
  }

  /// Whatever the edit was — a digit typed, one deleted, a paste — the
  /// field is rebuilt from the digits now in it (the newest four), so the
  /// colon is always in the right place and the caret always at the end.
  void _handleChanged(String text) {
    var digits = text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length > 4) digits = digits.substring(digits.length - 4);
    final seconds = _secondsFromDigits(digits);
    final shown = formatHoldTime(seconds);
    _controller.value = TextEditingValue(
      text: shown,
      selection: TextSelection.collapsed(offset: shown.length),
    );
    widget.onChanged(seconds);
  }

  /// "130" → 1 minute 30 seconds: the last two digits are seconds, whatever
  /// comes before is minutes. Seconds past 59 spill into the minutes.
  static int _secondsFromDigits(String digits) {
    if (digits.isEmpty) return 0;
    final padded = digits.padLeft(4, '0');
    final minutes = int.parse(padded.substring(0, padded.length - 2));
    final seconds = int.parse(padded.substring(padded.length - 2));
    return minutes * 60 + seconds;
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      focusNode: _focusNode,
      keyboardType: TextInputType.number,
      textAlign: TextAlign.center,
      onChanged: _handleChanged,
      contextMenuBuilder: _noContextMenu,
      cursorColor: AppColors.accentPrimary,
      style: monoStyle(
        size: 16,
        letterSpacing: 0,
        color: widget.reachedGoal ? AppColors.green : AppColors.textPrimary,
      ),
      decoration: const InputDecoration(
        isDense: true,
        isCollapsed: true,
        contentPadding: EdgeInsets.zero,
        border: InputBorder.none,
      ),
    );
  }
}

/// The kg cell of a reps-and-weight row. Behaves exactly like [_RepField] —
/// its own controller so the workout timer's rebuilds cannot clobber what is
/// being typed, and the value shows as a faded placeholder until the set is
/// logged. What it starts on is last session's load for the same set, so the
/// common case is checking the set off without touching the field at all.
class _WeightField extends StatefulWidget {
  final double weightKg;
  final bool completed;
  final bool isEdited;
  final ValueChanged<double> onChanged;
  final ValueChanged<bool> onFocusChanged;

  const _WeightField({
    super.key,
    required this.weightKg,
    required this.completed,
    required this.isEdited,
    required this.onChanged,
    required this.onFocusChanged,
  });

  @override
  State<_WeightField> createState() => _WeightFieldState();
}

class _WeightFieldState extends State<_WeightField> {
  late final TextEditingController _controller;
  final FocusNode _focusNode = FocusNode();

  bool get _showsValue => widget.completed || widget.isEdited;

  /// With nothing logged before, the field rests on zero rather than a dash —
  /// a load is a number you adjust up from, not a blank.
  String get _hintText =>
      widget.weightKg > 0 ? _weightText(widget.weightKg) : '0';

  String get _desiredText =>
      _showsValue && widget.weightKg > 0 ? _weightText(widget.weightKg) : '';

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: _desiredText);
    _focusNode.addListener(_onFocusChange);
  }

  @override
  void didUpdateWidget(_WeightField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focusNode.hasFocus) _syncText();
  }

  void _syncText() {
    if (_controller.text != _desiredText) {
      _controller.value = TextEditingValue(
        text: _desiredText,
        selection: TextSelection.collapsed(offset: _desiredText.length),
      );
    }
  }

  void _onFocusChange() {
    widget.onFocusChanged(_focusNode.hasFocus);
    if (_focusNode.hasFocus) {
      _controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _controller.text.length,
      );
    } else {
      _syncText();
    }
  }

  void _handleChanged(String text) {
    final parsed = double.tryParse(text.trim().replaceAll(',', '.'));
    // Typed in the display unit, stored in canonical kilograms.
    if (parsed != null) widget.onChanged(WeightUnitService.toKg(parsed));
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      focusNode: _focusNode,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textAlign: TextAlign.center,
      onChanged: _handleChanged,
      contextMenuBuilder: _noContextMenu,
      cursorColor: AppColors.accentPrimary,
      style: monoStyle(
        size: 16,
        letterSpacing: 0,
        color: AppColors.textPrimary,
      ),
      decoration: InputDecoration(
        isDense: true,
        isCollapsed: true,
        contentPadding: EdgeInsets.zero,
        border: InputBorder.none,
        hintText: _hintText,
        hintStyle: monoStyle(size: 16, letterSpacing: 0),
      ),
    );
  }
}

/// Floating "hide keyboard" button shown above the keyboard while a rep field
/// is focused (matches the Hevy-style dismiss control).
class _HideKeyboardButton extends StatelessWidget {
  final VoidCallback onTap;

  const _HideKeyboardButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: Container(
        width: 48,
        height: 40,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          boxShadow: const [
            BoxShadow(
              color: Color(0x40000000),
              blurRadius: 14,
              offset: Offset(0, 4),
            ),
          ],
        ),
        alignment: Alignment.center,
        child: const Icon(
          Icons.keyboard_hide_rounded,
          size: 22,
          color: Color(0xFF1C1C20),
        ),
      ),
    );
  }
}

// ── Header ────────────────────────────────────────────────────────────

class _WorkoutHeader extends StatelessWidget {
  final String title;
  final double progress;
  final VoidCallback onFinish;
  final VoidCallback onCollapse;

  /// What sits between the title row and the progress line — the status
  /// band — or null when it is hidden. The header grows and shrinks with
  /// it, so the line is always the header's bottom edge.
  final Widget? below;

  const _WorkoutHeader({
    required this.title,
    required this.progress,
    required this.onFinish,
    required this.onCollapse,
    this.below,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.bg,
      child: Column(
        children: [
          // Every control here draws at its own size but catches taps on
          // a 44pt-tall slot: the paddings are trimmed by the difference so
          // nothing moves on screen.
          Padding(
            padding: const EdgeInsets.fromLTRB(11, 5, 11, 8),
            child: Row(
              children: [
                Pressable(
                  semanticLabel: 'Leave workout',
                  onTap: onCollapse,
                  child: Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: const BoxDecoration(
                        color: AppColors.surface,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      // A cross, not a chevron: leaving is what it does —
                      // the sheet asks before anything logged is lost.
                      child: const Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 17.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Pressable(
                  semanticLabel: 'Finish workout',
                  onTap: onFinish,
                  child: Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    alignment: Alignment.center,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.accentPrimary,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Text(
                        'Finish',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            child: below ?? const SizedBox(width: double.infinity),
          ),
          SizedBox(
            height: 2,
            child: LayoutBuilder(
              builder: (context, constraints) => Stack(
                children: [
                  Container(color: Colors.white.withValues(alpha: 0.05)),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 350),
                    curve: Curves.easeOut,
                    width: constraints.maxWidth * progress.clamp(0.0, 1.0),
                    color: AppColors.accentPrimary,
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

// ── Exercise card ─────────────────────────────────────────────────────

class _WorkoutExerciseCard extends StatelessWidget {
  final TrainingRecommendationItem item;
  final List<_WorkoutSetDraft> sets;
  final bool isTimed;

  /// Per-set goal from the progression ladder; null for accessory
  /// exercises, which drop the GOAL column altogether.
  final int? goalValue;

  /// Load the ladder prescribes alongside [goalValue] on a weighted lift.
  final double? goalWeightKg;
  final int restSeconds;
  final void Function(int number) onToggleSet;
  final void Function(int number, int value) onValueChanged;
  final void Function(int number, double weightKg) onWeightChanged;
  final void Function(int number) onRemoveSet;

  /// A form was picked from the menu behind press and hold on a tick.
  final void Function(int number, bool poorForm) onSetForm;

  /// Shows the line that teaches press and hold, under this exercise's sets.
  final bool showPoorFormHint;
  final ValueChanged<bool> onRepFocusChanged;
  final VoidCallback onAddSet;
  final VoidCallback onRestTap;
  final VoidCallback onMenu;
  final VoidCallback onOpenDetail;

  /// A timed set with nothing logged yet opens the full-screen hold timer
  /// from its value cell instead of a number field.
  final void Function(int number) onStartHold;

  const _WorkoutExerciseCard({
    super.key,
    required this.item,
    required this.sets,
    required this.isTimed,
    required this.goalValue,
    required this.goalWeightKg,
    required this.restSeconds,
    required this.onToggleSet,
    required this.onValueChanged,
    required this.onWeightChanged,
    required this.onRemoveSet,
    required this.onSetForm,
    required this.showPoorFormHint,
    required this.onRepFocusChanged,
    required this.onAddSet,
    required this.onRestTap,
    required this.onMenu,
    required this.onOpenDetail,
    required this.onStartHold,
  });

  /// A reps-and-weight lift logs a load alongside its reps, so the grid takes
  /// its weight column and the LAST column reads "60×8".
  bool get isWeighted => item.exercise.isWeighted;

  /// The prescribed set, written the way the set itself is: a loaded lift
  /// carries its weight — "60kg×8" — where an unloaded one is a count.
  /// Null when there is no ladder behind this exercise, and the column goes.
  /// The per-set goal, stated once under the exercise name — "60kg × 8
  /// reps", the load leading the way the LAST cell reads — rather than
  /// repeated down a column. Each empty field whispers its own share of it,
  /// and a filled one reads green once it is met.
  String? get _goalLine {
    if (goalValue == null) return null;
    final value = isTimed
        ? formatHoldTime(goalValue!)
        : '$goalValue ${goalValue == 1 ? 'rep' : 'reps'}';
    final load = isWeighted && (goalWeightKg ?? 0) > 0
        ? '${_weightText(goalWeightKg!)}${WeightUnitService.unit.suffix} × '
        : '';
    return '$load$value';
  }

  /// Whether a set as entered meets its goal: the value at or past the goal
  /// value, and — on a loaded lift — the weight at or past the goal weight.
  bool _reachedGoal(_WorkoutSetDraft set) {
    final goal = goalValue;
    if (goal == null) return false;
    if (set.target < goal) return false;
    if (isWeighted && (goalWeightKg ?? 0) > 0) {
      return set.weightKg + 0.001 >= goalWeightKg!;
    }
    return true;
  }

  /// Every number in the row sets the same: the size the reps and kg fields
  /// take, so LAST and what is being typed read as one line of figures.
  static const double _figureSize = 16;

  TextStyle get _historyStyle => monoStyle(
        size: _figureSize,
        weight: FontWeight.w500,
        letterSpacing: 0,
        color: AppColors.textSecondary,
      );

  @override
  Widget build(BuildContext context) {
    // No card: the exercise is its name, the sets are a table of numbers, and
    // nothing is drawn around either.
    return Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Pressable(
                    onTap: onOpenDetail,
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            item.exercise.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                              letterSpacing: -0.42,
                              height: 1.15,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                // The menu's slot: the button itself is laid over the top-right
                // corner of the section (below), so its 44pt hit area can reach
                // past this row without growing it.
                const SizedBox(width: 36),
              ],
            ),
            if (_goalLine case final goal?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Text('Set goal',
                        style: monoStyle(size: 11, letterSpacing: 1.5)),
                    const SizedBox(width: 10),
                    Text(
                      goal.toUpperCase(),
                      style: monoStyle(
                        size: 11,
                        letterSpacing: 1.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            // Rest stays a line of its own — it is the one thing here you set
            // rather than log.
            Pressable(
              semanticLabel: 'Rest timer, ${_formatRestLabel(restSeconds)}',
              onTap: onRestTap,
              // The line is 11pt mono; its tap area is the full 44pt below it,
              // and the column heads sit right under that.
              child: Container(
                height: 44,
                alignment: Alignment.topLeft,
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    Text(
                      'Rest timer',
                      style: monoStyle(size: 11, letterSpacing: 1.5),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      _formatRestLabel(restSeconds).toUpperCase(),
                      style: monoStyle(
                        size: 11,
                        letterSpacing: 1.5,
                        color: restSeconds > 0
                            ? AppColors.accentPrimary
                            : AppColors.textSecondary,
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 15,
                      color: AppColors.textMuted,
                    ),
                  ],
                ),
              ),
            ),
            // Column heads
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 0, 8),
              child: _SetGridRow(
                leading: _columnHead('SET'),
                middle: _columnHead('LAST'),
                weight: isWeighted
                    ? _columnHead(
                        WeightUnitService.unit == WeightUnit.lb ? 'LBS' : 'KG')
                    : null,
                value: _columnHead(isTimed ? 'TIME' : 'REPS'),
                trailing: const SizedBox.shrink(),
              ),
            ),
            for (final set in sets) _buildSetRow(context, set),
            if (showPoorFormHint)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text(
                  'Press and hold the log button to rate your form.',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.45,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            Pressable(
              semanticLabel: 'Add set',
              onTap: onAddSet,
              // Text only, but the line is 44pt tall to the touch.
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.only(top: 12, bottom: 2),
                child: const Text(
                  '+  Add set',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.accentPrimary,
                  ),
                ),
              ),
            ),
          ],
        ),
        // The "…" menu, drawn where it always was (20pt, 3 down from the
        // name's top) but catching taps across 44×44.
        Positioned(
          top: 0,
          right: 0,
          child: Pressable(
            semanticLabel: 'Exercise options',
            onTap: onMenu,
            child: Container(
              width: 44,
              height: 44,
              alignment: Alignment.topRight,
              padding: const EdgeInsets.only(top: 3),
              child: const Icon(
                Icons.more_horiz_rounded,
                size: 20,
                color: AppColors.textMuted,
              ),
            ),
          ),
        ),
      ],
    );
  }

  static final _columnLabelStyle = monoStyle(size: 10, letterSpacing: 1.4);

  static Widget _fitted(Widget child) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.center,
        child: child,
      );

  /// A column head, kept to one line. Tracked-out mono is wider than it looks
  /// — SET alone is 22.2pt — and a head that wraps reads as a broken row
  /// rather than a narrow column.
  static Widget _columnHead(String label) => Text(
        label,
        maxLines: 1,
        softWrap: false,
        textAlign: TextAlign.center,
        style: _columnLabelStyle,
      );

  Widget _buildSetRow(BuildContext context, _WorkoutSetDraft set) {
    // The row was 50pt with 9pt of padding around 32pt fields; the tick's
    // 44pt hit box now carries most of that height, so the padding drops to
    // 3 and the row stays exactly where it was.
    final content = Padding(
      padding: const EdgeInsets.fromLTRB(8, 3, 0, 3),
      child: _SetGridRow(
        leading: Text(
          '${set.number}',
          textAlign: TextAlign.center,
          style: monoStyle(
            size: _figureSize,
            letterSpacing: 0,
            color: AppColors.textPrimary,
          ),
        ),
        // LAST scales down to its cell rather than clip — "62.5×12" runs
        // wider than "60×8".
        middle: _fitted(
          Text(
            set.previousLabel,
            maxLines: 1,
            softWrap: false,
            style: set.previousLabel == _noPreviousLabel
                ? _historyStyle.copyWith(color: AppColors.textMuted)
                : _historyStyle,
          ),
        ),
        weight: isWeighted
            ? _WeightField(
                key: ValueKey('kg-${item.exercise.id}-${set.number}'),
                weightKg: set.weightKg,
                completed: set.completed,
                isEdited: set.weightEdited,
                onChanged: (value) => onWeightChanged(set.number, value),
                onFocusChanged: onRepFocusChanged,
              )
            : null,
        // A timed set you have not logged yet is a hold waiting to happen:
        // its cell is a play pill into the timer. Once it carries a time —
        // logged or typed — the cell is the ordinary number field, so the
        // seconds can be corrected the way reps are.
        value: isTimed
            ? !set.completed && !set.isEdited
                ? _HoldStartPill(
                    key: ValueKey('hold-${item.exercise.id}-${set.number}'),
                    label: formatHoldTime(set.target),
                    onTap: () => onStartHold(set.number),
                  )
                : _TimeField(
                    key: ValueKey('time-${item.exercise.id}-${set.number}'),
                    seconds: set.target,
                    reachedGoal: _reachedGoal(set),
                    onChanged: (value) => onValueChanged(set.number, value),
                    onFocusChanged: onRepFocusChanged,
                  )
            : _RepField(
                key: ValueKey('rep-${item.exercise.id}-${set.number}'),
                value: set.target,
                completed: set.completed,
                isEdited: set.isEdited,
                reachedGoal: _reachedGoal(set),
                onChanged: (value) => onValueChanged(set.number, value),
                onFocusChanged: onRepFocusChanged,
              ),
        trailing: Builder(
          builder: (tickContext) => Pressable(
            selected: set.completed,
            semanticLabel: set.poorForm
                ? 'Set ${set.number} done, poor form'
                : set.completed
                    ? 'Set ${set.number} done'
                    : 'Mark set ${set.number} done',
            onTap: () => onToggleSet(set.number),
            onLongPress: () => _pickForm(tickContext, set),
            // A 24pt tick inside a 44×44 hit box, held to the right edge
            // where the tick has always sat.
            child: Container(
              width: 44,
              height: 44,
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 8),
              child: _SetTick(
                logged: set.completed,
                poorForm: set.poorForm,
              ),
            ),
          ),
        ),
      ),
    );

    // A logged set is tinted across every column — the whole line is done,
    // not just the tick at the end of it. The tint bleeds back out over the
    // list's side padding so it runs edge to edge, and squares off: a fill
    // that reaches the screen has no corners to round. It replaces the
    // hairline rather than sitting under it.
    final row = set.completed
        ? Stack(
            fit: StackFit.passthrough,
            clipBehavior: Clip.none,
            children: [
              const Positioned(
                top: 0,
                bottom: 0,
                left: -_workoutSidePadding,
                right: -_workoutSidePadding,
                child: ColoredBox(color: AppColors.greenSoft),
              ),
              content,
            ],
          )
        : DecoratedBox(
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.cardHighlight)),
            ),
            child: content,
          );

    if (sets.length <= 1) return row;

    return Dismissible(
      key: ObjectKey(set.identity),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        color: _workoutDanger.withValues(alpha: 0.9),
        child: const Icon(
          Icons.delete_outline_rounded,
          size: 18,
          color: Colors.white,
        ),
      ),
      onDismissed: (_) => onRemoveSet(set.number),
      child: row,
    );
  }

  /// The menu behind press and hold on a tick: good form or poor form,
  /// opened right under the tick so the choice is one short move away.
  Future<void> _pickForm(BuildContext tickContext, _WorkoutSetDraft set) async {
    HapticFeedback.mediumImpact();
    final box = tickContext.findRenderObject()! as RenderBox;
    final overlay =
        Overlay.of(tickContext).context.findRenderObject()! as RenderBox;
    final topLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
    final bottom = topLeft.dy + box.size.height;
    final poorForm = await showMenu<bool>(
      context: tickContext,
      position: RelativeRect.fromLTRB(
        topLeft.dx,
        bottom,
        overlay.size.width - topLeft.dx - box.size.width,
        overlay.size.height - bottom,
      ),
      color: AppColors.surface2,
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      menuPadding: const EdgeInsets.symmetric(vertical: 4),
      items: const [
        PopupMenuItem(
          value: false,
          height: 48,
          child: _FormOption(label: 'Good form', poorForm: false),
        ),
        PopupMenuDivider(height: 1),
        PopupMenuItem(
          value: true,
          height: 48,
          child: _FormOption(label: 'Poor form', poorForm: true),
        ),
      ],
    );
    if (poorForm != null) onSetForm(set.number, poorForm);
  }
}

/// A set's tick: gray while the set waits, dark on green once it is logged
/// (the way every other done-state tick in the app is drawn), and a wave on
/// amber when it was logged with poor form, so the mark is a shape as well
/// as a colour.
class _SetTick extends StatelessWidget {
  final bool logged;
  final bool poorForm;

  const _SetTick({required this.logged, required this.poorForm});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: poorForm
            ? AppColors.amber
            : logged
                ? AppColors.green
                : Colors.transparent,
        shape: BoxShape.circle,
        border:
            logged ? null : Border.all(color: AppColors.surface3, width: 1.5),
      ),
      alignment: Alignment.center,
      child: poorForm
          ? const CustomPaint(
              key: ValueKey('poor-form-mark'),
              size: Size(14, 14),
              painter: _PoorFormMarkPainter(AppColors.bg),
            )
          : Icon(
              Icons.check_rounded,
              size: 14,
              color: logged ? AppColors.bg : AppColors.textMuted,
            ),
    );
  }
}

/// One line of the form menu: the tick the choice leaves on the set, then
/// its name.
class _FormOption extends StatelessWidget {
  final String label;
  final bool poorForm;

  const _FormOption({required this.label, required this.poorForm});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _SetTick(logged: true, poorForm: poorForm),
        const SizedBox(width: 12),
        Text(
          label,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}

/// Shared grid used by the set header and set rows:
/// set number · last session · [goal] · [kg] · value · check.
///
/// Both middle columns are optional. A lift with no prescribed target drops
/// GOAL rather than filling it with a dash, and a loaded lift takes a KG
/// column — where every column tightens to make room, since the row still
/// has to fit a phone.
class _SetGridRow extends StatelessWidget {
  final Widget leading;
  final Widget middle;
  final Widget? weight;
  final Widget value;
  final Widget trailing;

  const _SetGridRow({
    required this.leading,
    required this.middle,
    this.weight,
    required this.value,
    required this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final loaded = weight != null;
    const gap = SizedBox(width: 10);

    return Row(
      children: [
        // Wide enough for the word SET, which at this tracking is 22.2pt and
        // wraps its T onto a second line in anything narrower.
        SizedBox(width: 30, child: leading),
        gap,
        Expanded(child: middle),
        if (loaded) ...[
          gap,
          SizedBox(width: 56, child: weight),
        ],
        gap,
        SizedBox(width: loaded ? 56 : 70, child: value),
        // No gap: the 44pt slot already holds the old gap and the row's
        // right padding, with the tick drawn at their far edge.
        SizedBox(width: 44, child: trailing),
      ],
    );
  }
}

// ── Add exercise ──────────────────────────────────────────────────────

class _AddExerciseButton extends StatelessWidget {
  final VoidCallback onTap;

  const _AddExerciseButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 15),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(kCardRadius),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.09),
            width: 1.5,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 21,
              height: 21,
              decoration: const BoxDecoration(
                color: AppColors.accentSoft,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: const Icon(
                Icons.add_rounded,
                size: 14,
                color: AppColors.accentPrimary,
              ),
            ),
            const SizedBox(width: 9),
            const Text(
              'Add exercise',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.accentPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Sheets ────────────────────────────────────────────────────────────

class _SheetShell extends StatelessWidget {
  final List<Widget> children;

  const _SheetShell({required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.bg,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetRow extends StatelessWidget {
  final String label;
  final bool danger;
  final bool enabled;
  final bool withDivider;
  final VoidCallback onTap;

  const _SheetRow({
    required this.label,
    this.danger = false,
    this.enabled = true,
    this.withDivider = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.35,
      child: Container(
        decoration: BoxDecoration(
          border: withDivider
              ? const Border(top: BorderSide(color: AppColors.divider))
              : null,
        ),
        child: Pressable(
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: danger ? _workoutDanger : AppColors.textPrimary,
                      letterSpacing: -0.15,
                    ),
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: AppColors.textMuted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ExerciseMenuSheet extends StatelessWidget {
  final TrainingRecommendationItem item;
  final String targetLabel;
  final bool canReorder;
  final bool inSkillTree;

  const _ExerciseMenuSheet({
    required this.item,
    required this.targetLabel,
    required this.canReorder,
    required this.inSkillTree,
  });

  @override
  Widget build(BuildContext context) {
    void pick(_ExerciseAction action) => Navigator.of(context).pop(action);

    return _SheetShell(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 0, 2, 14),
          child: Row(
            children: [
              IconTile(
                icon: programPatternIcon(item.exercise.category),
                size: 42,
                tint: true,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.exercise.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                        letterSpacing: -0.17,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      targetLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Pressable(
                onTap: () => Navigator.of(context).pop(),
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: const BoxDecoration(
                    color: AppColors.surface2,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.close_rounded,
                    size: 15,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
        SurfaceCard(
          clip: true,
          child: Column(
            children: [
              _SheetRow(
                label: 'How to perform',
                onTap: () => pick(_ExerciseAction.howToPerform),
              ),
              _SheetRow(
                label: 'Trends',
                withDivider: true,
                onTap: () => pick(_ExerciseAction.trends),
              ),
              if (inSkillTree)
                _SheetRow(
                  label: 'View in skill tree',
                  withDivider: true,
                  onTap: () => pick(_ExerciseAction.viewInSkillTree),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SurfaceCard(
          clip: true,
          child: Column(
            children: [
              _SheetRow(
                label: 'Reorder exercises',
                enabled: canReorder,
                onTap: () => pick(_ExerciseAction.reorderExercises),
              ),
              _SheetRow(
                label: 'Replace exercise',
                withDivider: true,
                onTap: () => pick(_ExerciseAction.replaceExercise),
              ),
              _SheetRow(
                label: 'Remove exercise',
                danger: true,
                withDivider: true,
                onTap: () => pick(_ExerciseAction.removeExercise),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RestPickerSheet extends StatelessWidget {
  final String exerciseName;
  final int currentValue;

  const _RestPickerSheet({
    required this.exerciseName,
    required this.currentValue,
  });

  @override
  Widget build(BuildContext context) {
    final options = List<int>.from(_restOptions);
    if (!options.contains(currentValue)) {
      options
        ..add(currentValue)
        ..sort();
    }

    return _SheetShell(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 0, 2, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Rest timer',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                  letterSpacing: -0.17,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                '$exerciseName · starts after each logged set',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        SurfaceCard(
          clip: true,
          child: Column(
            children: [
              for (var i = 0; i < options.length; i++)
                Container(
                  decoration: BoxDecoration(
                    border: i > 0
                        ? const Border(
                            top: BorderSide(color: AppColors.divider),
                          )
                        : null,
                  ),
                  child: Pressable(
                    onTap: () => Navigator.of(context).pop(options[i]),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 13, 16, 13),
                      child: Row(
                        children: [
                          Icon(
                            Icons.timer_outlined,
                            size: 15,
                            color: options[i] == 0
                                ? AppColors.textMuted
                                : options[i] == currentValue
                                    ? AppColors.accentPrimary
                                    : AppColors.textSecondary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              _formatRestLabel(options[i]),
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: options[i] == currentValue
                                    ? AppColors.accentPrimary
                                    : AppColors.textPrimary,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          if (options[i] == currentValue)
                            const Icon(
                              Icons.check_rounded,
                              size: 16,
                              color: AppColors.accentPrimary,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FinishWorkoutSheet extends StatelessWidget {
  final String title;
  final String dateLabel;

  /// Only read against each other: a set still unlogged is worth a word
  /// before the workout is saved without it.
  final int completedSets;
  final int totalSets;

  const _FinishWorkoutSheet({
    required this.title,
    required this.dateLabel,
    required this.completedSets,
    required this.totalSets,
  });

  @override
  Widget build(BuildContext context) {
    final missing = totalSets - completedSets;

    return _SheetShell(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Finish workout?',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                  letterSpacing: -0.38,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '$title · $dateLabel',
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        if (missing > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
            child: Text(
              '$missing set${missing == 1 ? ' isn’t' : 's aren’t'} '
              'logged yet — unlogged sets won’t count toward your '
              'progress.',
              style: const TextStyle(
                fontSize: 14,
                color: AppColors.amber,
                height: 1.5,
              ),
            ),
          ),
        const SizedBox(height: 16),
        PillButton(
          label: 'Save workout',
          onTap: () => Navigator.of(context).pop(true),
        ),
        Center(
          child: Pressable(
            onTap: () => Navigator.of(context).pop(false),
            child: const Padding(
              padding: EdgeInsets.fromLTRB(20, 15, 20, 2),
              child: Text(
                'Keep training',
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ConfirmSheet extends StatelessWidget {
  final String title;
  final String message;
  final String confirmLabel;
  final String cancelLabel;

  /// The confirm button's fill: danger for the destructive asks this sheet
  /// mostly carries, the accent for a plain yes.
  final Color confirmColor;

  const _ConfirmSheet({
    required this.title,
    required this.message,
    required this.confirmLabel,
    required this.cancelLabel,
    this.confirmColor = _workoutDanger,
  });

  @override
  Widget build(BuildContext context) {
    return _SheetShell(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                  letterSpacing: -0.38,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                message,
                style: const TextStyle(
                  fontSize: 13.5,
                  color: AppColors.textSecondary,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Pressable(
          onTap: () => Navigator.of(context).pop(true),
          child: Container(
            height: 52,
            width: double.infinity,
            decoration: BoxDecoration(
              color: confirmColor,
              borderRadius: BorderRadius.circular(26),
            ),
            alignment: Alignment.center,
            child: Text(
              confirmLabel,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: Colors.white,
                letterSpacing: -0.2,
              ),
            ),
          ),
        ),
        Center(
          child: Pressable(
            onTap: () => Navigator.of(context).pop(false),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 15, 20, 2),
              child: Text(
                cancelLabel,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ── Rest countdown & toast ────────────────────────────────────────────

/// Rest, across the foot of the workout. It sits over the list rather than
/// floating above it because rest is the state the screen is in, not a
/// notice about it — and while it is up, the two things you might want are
/// more rest or less, so they are a thumb's reach from the clock.
class _RestTimerBar extends StatelessWidget {
  final String label;

  /// Rest still to run, 0–1. Drains left to right along the top edge.
  final double progress;
  final ValueChanged<int> onAdjust;
  final VoidCallback onSkip;

  const _RestTimerBar({
    required this.label,
    required this.progress,
    required this.onAdjust,
    required this.onSkip,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface2,
        border: Border(top: BorderSide(color: AppColors.cardHighlight)),
        boxShadow: [
          BoxShadow(
            color: Color(0x8C000000),
            offset: Offset(0, -8),
            blurRadius: 28,
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // The clock read as a line: how much rest is left, without doing
          // arithmetic on the digits.
          SizedBox(
            height: _restBarProgressHeight,
            width: double.infinity,
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: progress.clamp(0.0, 1.0),
              child: const ColoredBox(color: AppColors.accentPrimary),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: Row(
                children: [
                  _RestAdjustButton(
                    label: '−10',
                    onTap: () => onAdjust(-10),
                  ),
                  Expanded(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 27,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                        letterSpacing: -0.5,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  _RestAdjustButton(
                    label: '+10',
                    onTap: () => onAdjust(10),
                  ),
                  const SizedBox(width: 10),
                  Pressable(
                    onTap: onSkip,
                    child: Container(
                      height: _restBarControlHeight,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.accentPrimary,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Text(
                        'Skip',
                        // Same face as the header's Finish button, so the
                        // two blue actions on this screen read as one kind.
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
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

class _RestAdjustButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _RestAdjustButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: Container(
        height: _restBarControlHeight,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: AppColors.textSecondary,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

class _WorkoutToast extends StatelessWidget {
  final String message;

  const _WorkoutToast({required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surface2,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x80000000),
            offset: Offset(0, 12),
            blurRadius: 32,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.check_rounded, size: 15, color: AppColors.green),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              message,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Reorder page ──────────────────────────────────────────────────────

// ── Empty state ───────────────────────────────────────────────────────

class _EmptyWorkoutState extends StatelessWidget {
  final VoidCallback onAddExercise;

  const _EmptyWorkoutState({
    required this.onAddExercise,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 40),
      child: SurfaceCard(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'No exercises queued for this session.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: AppColors.textSecondary,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            PillButton(
              label: 'Add exercise',
              icon: Icons.add_rounded,
              onTap: onAddExercise,
            ),
          ],
        ),
      ),
    );
  }
}

// ── Drafts & helpers ──────────────────────────────────────────────────

class _WorkoutSetDraft {
  final int number;
  final int target;

  /// Load for this set, on a reps-and-weight lift. Seeded from the last
  /// session's matching set, the way [target] is seeded from the prescribed
  /// progression, and 0 on everything that isn't loaded.
  final double weightKg;
  final String previousLabel;
  final bool completed;

  /// The reps (or seconds) were typed. Kept apart from [weightEdited] so a
  /// load typed first cannot make the reps cell read as filled — each field
  /// materialises only on its own edit, or when the set is checked off.
  final bool isEdited;

  /// The load was typed into the kg field.
  final bool weightEdited;

  /// Logged, but marked as done with poor form. Only a logged set carries
  /// it, and un-logging the set drops it.
  final bool poorForm;

  /// Stays with the set through renumbering, so a row keeps its identity
  /// when the set before it is removed — a key built from the number would
  /// hand a dismissed row's state to the set that slides into its slot.
  final Object identity;

  _WorkoutSetDraft({
    required this.number,
    required this.target,
    this.weightKg = 0,
    required this.previousLabel,
    this.completed = false,
    this.isEdited = false,
    this.weightEdited = false,
    this.poorForm = false,
    Object? identity,
  }) : identity = identity ?? Object();

  bool get hasData => (completed || isEdited || weightEdited) && target > 0;

  _WorkoutSetDraft copyWith({
    int? number,
    int? target,
    double? weightKg,
    String? previousLabel,
    bool? completed,
    bool? isEdited,
    bool? weightEdited,
    bool? poorForm,
  }) {
    return _WorkoutSetDraft(
      number: number ?? this.number,
      target: target ?? this.target,
      weightKg: weightKg ?? this.weightKg,
      previousLabel: previousLabel ?? this.previousLabel,
      completed: completed ?? this.completed,
      isEdited: isEdited ?? this.isEdited,
      weightEdited: weightEdited ?? this.weightEdited,
      poorForm: poorForm ?? this.poorForm,
      identity: identity,
    );
  }
}

/// The mark inside the tick of a set done with poor form: one wave, drawn
/// at the weight of the check it replaces.
class _PoorFormMarkPainter extends CustomPainter {
  final Color color;

  const _PoorFormMarkPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final mid = size.height / 2;
    final rise = size.height * 0.34;
    final path = Path()
      ..moveTo(w * 0.12, mid)
      ..cubicTo(w * 0.25, mid - rise, w * 0.38, mid - rise, w * 0.5, mid)
      ..cubicTo(w * 0.62, mid + rise, w * 0.75, mid + rise, w * 0.88, mid);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_PoorFormMarkPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// A load as the app writes it inside a row: converted to the display unit,
/// whole numbers stay whole, halves keep their decimal. No unit suffix — the
/// column is already headed KG or LBS.
String _weightText(double weightKg) => WeightUnitService.displayText(weightKg);

/// A hold's length as every cell of the workout writes it: mm:ss, minutes
/// padded too, so 20 seconds is "00:20" and a minute and a half "01:30".
/// One shape for goal, last, logged and typed, so the eye never has to
/// re-parse a bare number as seconds.
String formatHoldTime(int seconds) {
  final safe = seconds.clamp(0, 99 * 60 + 59);
  final minutes = safe ~/ 60;
  final remainder = safe % 60;
  return '${minutes.toString().padLeft(2, '0')}:'
      '${remainder.toString().padLeft(2, '0')}';
}

/// The set logged at [index] in the last session's [sets], or null when that
/// session logged fewer. Only done sets are saved, so a session cut short
/// has nothing to show for the sets it never reached.
ExerciseSet? lastSessionSetAt(List<ExerciseSet>? sets, int index) =>
    sets == null || index < 0 || index >= sets.length ? null : sets[index];

/// What the last session's matching set read as, for the LAST column. Reps
/// are a count and holds are mm:ss; anything carrying load leads with it —
/// "60×8", or "20×00:30" for a loaded hold. The load carries no unit: the
/// KG / LBS column head beside it says which, and the row has no room to
/// say it twice. The × sits flush — in a mono face a space either side is
/// a whole figure's width of nothing.
String previousSetLabel(Exercise exercise, ExerciseSet? set) {
  if (set == null) return _noPreviousLabel;
  final load = exercise.isWeighted ? '${_weightText(set.weightKg)}×' : '';

  if (exercise.isTimed) {
    return set.durationSeconds > 0
        ? '$load${formatHoldTime(set.durationSeconds)}'
        : _noPreviousLabel;
  }
  return set.reps > 0 ? '$load${set.reps}' : _noPreviousLabel;
}

String _formatRestLabel(int seconds) {
  if (seconds <= 0) return 'Off';
  if (seconds < 60) return '${seconds}s';
  final minutes = seconds ~/ 60;
  final remainder = seconds % 60;
  if (remainder == 0) return '$minutes min';
  return '$minutes:${remainder.toString().padLeft(2, '0')}';
}

/// The rest clock, always mm:ss — the minutes are padded too, so the digits
/// do not shift under the eye as the count passes a minute.
String _formatCountdownLabel(int seconds) {
  final safeSeconds = seconds.clamp(0, 59 * 60 + 59);
  final minutes = safeSeconds ~/ 60;
  final remainder = safeSeconds % 60;
  return '${minutes.toString().padLeft(2, '0')}:'
      '${remainder.toString().padLeft(2, '0')}';
}

// Timed detection lives in ExerciseProgressionService so the targets shown
// in a workout are exactly the targets that advance progression.
bool _isTimedExercise(Exercise exercise) =>
    ExerciseProgressionService.isTimedExercise(exercise);

TrainingTrack _trackForExercise(Exercise exercise) {
  switch (exercise.category) {
    case ExerciseCategory.skill:
    case ExerciseCategory.other:
      return TrainingTrack.skillWork;
    case ExerciseCategory.verticalPush:
      return TrainingTrack.verticalPush;
    case ExerciseCategory.horizontalPush:
      return TrainingTrack.horizontalPush;
    case ExerciseCategory.verticalPull:
      return TrainingTrack.verticalPull;
    case ExerciseCategory.horizontalPull:
      return TrainingTrack.horizontalPull;
    case ExerciseCategory.core:
      return TrainingTrack.core;
    case ExerciseCategory.squat:
      return TrainingTrack.squat;
    case ExerciseCategory.hinge:
      return TrainingTrack.hinge;
  }
}

enum _ExerciseAction {
  howToPerform,
  trends,
  viewInSkillTree,
  reorderExercises,
  replaceExercise,
  removeExercise,
}

class _ActiveRestTimer {
  final String exerciseId;
  final DateTime endsAt;
  final int totalSeconds;

  const _ActiveRestTimer({
    required this.exerciseId,
    required this.endsAt,
    required this.totalSeconds,
  });

  _ActiveRestTimer copyWith({
    String? exerciseId,
    DateTime? endsAt,
    int? totalSeconds,
  }) {
    return _ActiveRestTimer(
      exerciseId: exerciseId ?? this.exerciseId,
      endsAt: endsAt ?? this.endsAt,
      totalSeconds: totalSeconds ?? this.totalSeconds,
    );
  }
}
