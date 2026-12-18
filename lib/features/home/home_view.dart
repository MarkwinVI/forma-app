import 'package:flutter/material.dart';

import '../../core/format/dates.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/loading_indicator.dart';
import '../../core/widgets/polished.dart';
import '../../data/catalog/exercise_catalog.dart';
import '../../core/widgets/type_led.dart';
import '../../data/models/exercise_model.dart';
import '../../data/models/exercise_progress_model.dart';
import '../../data/models/skill_track_model.dart';
import '../../data/models/training_program_model.dart';
import '../../data/models/workout_history_model.dart';
import '../../data/services/analytics_service.dart';
import '../../data/services/auth_service.dart';
import '../../data/services/dev_clock_service.dart';
import '../../data/services/exercise_log_service.dart';
import '../../data/services/progress_service.dart';
import '../../data/services/progression_event_service.dart';
import '../../data/services/skill_track_service.dart';
import '../../data/services/train_tips_service.dart';
import '../../data/services/training_program_service.dart';
import '../../data/services/training_program_store_service.dart';
import '../../data/services/training_schedule_service.dart';
import '../exercises/exercise_detail_view.dart';
import '../membership/membership_scope.dart';
import 'home_dashboard_metrics.dart';
import 'live_workout_view.dart';
import 'program_workout_editor_view.dart';
import 'quick_session_intro_view.dart';
import 'quick_sessions.dart';
import 'quick_sessions_view.dart';
import 'schedule_reorder.dart';
import 'session_overview_view.dart';
import 'weekly_quota.dart';
import 'widgets/program_day_card.dart';
import 'widgets/program_workout_sheet.dart';
import 'widgets/quick_sessions_section.dart';
import 'widgets/rest_day_view.dart';
import 'widgets/train_day_page.dart';
import 'widgets/today_workout_card.dart';
import 'widgets/week_widgets.dart';
import '../data/past_workout_detail_view.dart';

/// Train tab — today's workout as a performance list (planned exercises with
/// last result and change vs the previous attempt) plus a coaching tip.
class HomeView extends StatefulWidget {
  final bool isActive;

  const HomeView({
    super.key,
    this.isActive = false,
  });

  @override
  State<HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends State<HomeView> with WidgetsBindingObserver {
  final _progressService = ProgressService();
  final _devClockService = DevClockService();
  final _exerciseLogService = ExerciseLogService();
  final _trainingProgramService = TrainingProgramService();
  final _trainingProgramStoreService = TrainingProgramStoreService();
  final _scheduleReorderStore = ScheduleReorderStore();
  final _trainTipsService = TrainTipsService();

  /// The next days as the user rearranged them in the schedule, when they
  /// have; read only while it still holds — see [ScheduleReorder.holds].
  ScheduleReorder? _scheduleReorder;
  final _trainingScheduleService = TrainingScheduleService();
  final _skillTrackService = SkillTrackService();
  final _progressionEventService = ProgressionEventService();

  bool _loading = true;

  /// The tip a new program is on; null once they are read, and on an
  /// account that was not set up on this device.
  TrainTip? _tip;
  Map<String, ExerciseStatus> _progressMap = {};
  Map<String, ExerciseProgress> _progressEntries = {};
  List<PastWorkout> _pastWorkouts = const [];

  /// Exercises the program moved the user onto that have not been trained
  /// since — they carry a "Lvl up" or "New" tag in today's list.
  Map<String, TodayRowTag> _rowTags = const {};

  /// True from a workout being saved until the tab has re-read itself.
  bool _refreshingAfterWorkout = false;

  /// The day the tab last read itself on, to notice a new one on resume.
  DateTime? _loadedOn;

  List<SkillTrack> _skillTracks = const [];
  TrainingProgramLogicSnapshot? _logicSnapshot;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    workoutSavedSignal.addListener(_onWorkoutSaved);
    _loadHomeData();
  }

  /// Back in the foreground on a later day than the tab last read itself:
  /// what it shows as today is yesterday. Come back to today and re-read.
  /// The same day is left alone — a selected day stays selected.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted) return;
    final loadedOn = _loadedOn;
    if (loadedOn == null) return;
    final today = TrainingScheduleService.dateOnly(_devClockService.now());
    if (TrainingScheduleService.daysBetween(loadedOn, today) == 0) return;
    _loadHomeData();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    workoutSavedSignal.removeListener(_onWorkoutSaved);
    super.dispose();
  }

  /// A workout was saved — the finish screens are still up. Come back to
  /// today and re-read now, so the tab is already the finished day when the
  /// user returns to it. Until the read lands, the loader stands in for a
  /// day that is about to be wrong.
  void _onWorkoutSaved() {
    if (!mounted) return;
    setState(() => _refreshingAfterWorkout = true);
    _loadHomeData().whenComplete(() {
      if (mounted) setState(() => _refreshingAfterWorkout = false);
    });
  }

  @override
  void didUpdateWidget(covariant HomeView oldWidget) {
    super.didUpdateWidget(oldWidget);

    // The shell keeps tabs alive in an IndexedStack, so re-fetch whenever
    // this tab becomes active — a workout logged or the program edited on
    // another tab would otherwise leave the day stale.
    if (!oldWidget.isActive && widget.isActive) {
      _loadHomeData();
    }
  }

  Future<void> _loadHomeData() async {
    final userId = AuthService().currentUser?.id;
    if (userId == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }

    try {
      await _devClockService.loadOffset();
      _loadedOn = TrainingScheduleService.dateOnly(_devClockService.now());
      final results = await Future.wait([
        _progressService.fetchAll(userId),
        _trainingProgramStoreService.fetchProgramLogic(userId),
        _exerciseLogService.fetchPastWorkouts(userId),
      ]);
      final pastWorkouts = results[2] as List<PastWorkout>;

      // A rearranged schedule is the device's own; without it the tab
      // simply reads the program's rhythm.
      ScheduleReorder? scheduleReorder;
      try {
        scheduleReorder = await _scheduleReorderStore.load(userId);
      } catch (error, stackTrace) {
        debugPrint('Failed to load the schedule order: $error\n$stackTrace');
      }

      TrainTip? tip;
      try {
        tip = await _trainTipsService.current(userId);
      } catch (error, stackTrace) {
        debugPrint('Failed to load the Train tip: $error\n$stackTrace');
      }

      // Which of today's exercises are freshly levelled up. Best effort: a
      // failed lookup just means no tags this time round.
      var rowTags = const <String, TodayRowTag>{};
      try {
        rowTags = TodayWorkoutContent.rowTags(
          activations: await _progressionEventService.fetchActivations(userId),
          pastWorkouts: pastWorkouts,
        );
      } catch (error, stackTrace) {
        debugPrint('Failed to load level-ups: $error\n$stackTrace');
      }

      final logic = results[1] as TrainingProgramLogicSnapshot?;
      // Skills-as-tracks: seeded on first use from the legacy lane
      // selections + goals, so existing users keep what they trained.
      var skillTracks = const <SkillTrack>[];
      if (logic != null) {
        try {
          skillTracks = await _skillTrackService.getOrSeed(
            userId,
            laneSelections: {
              ..._trainingProgramService.defaultBranchSelections(),
              ...logic.branchSelections,
            },
            goalSkillIds: logic.program.setupGoalIds,
          );
        } catch (error, stackTrace) {
          debugPrint('Failed to load skill tracks: $error\n$stackTrace');
        }
      }

      if (!mounted) return;
      final progress = results[0] as List<ExerciseProgress>;
      setState(() {
        _progressEntries = {
          for (final item in progress) item.exerciseId: item,
        };
        _progressMap = {
          for (final item in progress) item.exerciseId: item.status,
        };
        _logicSnapshot = logic;
        _pastWorkouts = pastWorkouts;
        _scheduleReorder = scheduleReorder;
        _tip = tip;
        _rowTags = rowTags;
        _skillTracks = skillTracks;
        _loading = false;
      });
    } catch (error, stackTrace) {
      debugPrint('Failed to load home data: $error\n$stackTrace');
      if (!mounted) return;
      setState(() => _loading = false);
      // With an older read still on screen, the day stays up and the
      // failure is a passing note with a way to try again; with nothing to
      // show, the body itself becomes the error state (see build).
      if (_logicSnapshot != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text("Couldn't refresh your training data."),
            action: SnackBarAction(label: 'Retry', onPressed: _retryLoad),
          ),
        );
      }
    }
  }

  void _retryLoad() {
    if (!mounted) return;
    setState(() => _loading = true);
    _loadHomeData();
  }

  _TrainSnapshot? _buildSnapshot() {
    final snapshot = _logicSnapshot;
    if (snapshot == null) return null;

    final programType = snapshot.program.programType;
    final scheduleVariant = snapshot.program.scheduleVariant;
    final now = _devClockService.now();
    // Lane view bridges skill tracks into lane-keyed consumers (dashboards,
    // config fallback); the actual session items come from the tracks.
    final branchSelections = {
      ..._trainingProgramService.defaultBranchSelections(),
      ...snapshot.branchSelections,
      ..._trainingProgramService.laneSelectionsFromTracks(_skillTracks),
    };
    final sessionItemsConfig = _sessionItemsConfigFor(snapshot.program);
    final lastPlannedWorkout = _latestPlannedWorkout();
    // The plan is anchored on the stored program pointer, not on workout
    // history, so deleting an older session leaves the schedule alone —
    // history only fills in which days already have a workout on them.
    // History is the fallback for the case where the pointer was never
    // written (a failed save on the very first session).
    final anchorDate =
        snapshot.state.lastCompletedAt ?? lastPlannedWorkout?.loggedAt;
    final anchorSessionType = snapshot.state.lastSessionType ??
        (lastPlannedWorkout == null
            ? null
            : TrainingSessionTypeX.fromDbValue(lastPlannedWorkout.sessionType));
    final completedSessions = {
      for (final workout in _pastWorkouts)
        if (workout.affectsSchedule)
          TrainingScheduleService.dateOnly(workout.loggedAt):
              TrainingSessionTypeX.fromDbValue(workout.sessionType),
    };
    final dayMask =
        TrainingScheduleService.dayMaskFrom(snapshot.program.variationRules);
    final today = TrainingScheduleService.dateOnly(now);
    final scheduleWindow = _trainingScheduleService.buildWindow(
      programType: programType,
      frequencyPerWeek: snapshot.program.frequencyPerWeek,
      dayMask: dayMask,
      currentStepIndex: snapshot.state.nextStepIndex,
      currentSessionType: snapshot.state.nextSessionType,
      lastPlannedWorkoutAt: anchorDate,
      lastCompletedSessionType: anchorSessionType,
      completedSessions: completedSessions,
      now: now,
    );
    // The program's rhythm from today: its sessions in order, with the
    // days off its spacing puts between them. The tab reads it as a
    // suggestion — which session is next, whether today is a day off —
    // and never as a commitment: nothing in it can be missed.
    final rhythm = _trainingScheduleService.buildWindow(
      programType: programType,
      frequencyPerWeek: snapshot.program.frequencyPerWeek,
      dayMask: dayMask,
      currentStepIndex: snapshot.state.nextStepIndex,
      currentSessionType: snapshot.state.nextSessionType,
      lastPlannedWorkoutAt: anchorDate,
      lastCompletedSessionType: anchorSessionType,
      completedSessions: completedSessions,
      daysBeforeToday: 0,
      daysAfterToday: 20,
      now: now,
    );
    final plan = _applyReorder(
      rhythm: rhythm.days,
      today: today,
      signature: ScheduleReorder.signatureFor(
        programType: programType,
        frequencyPerWeek: snapshot.program.frequencyPerWeek,
        dayMask: dayMask,
      ),
      completedSessions: completedSessions,
      followOn: (anchorDate, anchorType, sessions) => _trainingScheduleService
          .buildWindow(
            programType: programType,
            frequencyPerWeek: snapshot.program.frequencyPerWeek,
            dayMask: dayMask,
            currentStepIndex: snapshot.state.nextStepIndex,
            currentSessionType: snapshot.state.nextSessionType,
            lastPlannedWorkoutAt: anchorDate,
            lastCompletedSessionType: anchorType,
            completedSessions: sessions,
            daysBeforeToday: 0,
            daysAfterToday: 20,
            now: now,
          )
          .days,
    );
    final trainedToday = _workoutForDate(today, plannedOnly: true);
    final lineUp = [
      for (final day in plan)
        if (!day.isRestDay &&
            !day.isCompleted &&
            !(day.isToday && trainedToday != null))
          day,
    ];
    final next = lineUp.isEmpty
        ? PlannedScheduleDay(
            date: today,
            sessionType: snapshot.state.nextSessionType,
            stepIndex: snapshot.state.nextStepIndex,
          )
        : lineUp.first;
    final schedule = HomeScheduleResolution(
      effectiveStepIndex: next.stepIndex,
      effectiveSessionType: next.sessionType,
      todayPosition: scheduleWindow.days.indexWhere((day) => day.isToday),
      completedToday: trainedToday != null,
    );
    // Planned for today whichever day the rhythm had it on: started
    // today is where it is trained.
    DailyTrainingRecommendation recommendationFor(PlannedScheduleDay day) =>
        _trainingProgramService.buildToday(
          progressMap: _progressMap,
          programType: programType,
          sessionType: day.sessionType,
          branchSelections: branchSelections,
          sessionItemsConfig: sessionItemsConfig,
          skillTracks: _skillTracks,
          equipment: programEquipment(snapshot.program.variationRules),
          plannedDate: today,
          plannedStepIndex: day.stepIndex,
        );
    final recommendation = recommendationFor(next);
    final masterySettings = MasteryTargetSettings.fromVariationRules(
      snapshot.program.variationRules,
    );

    final programWorkouts = [
      for (final workout in _pastWorkouts)
        if (workout.affectsSchedule) workout,
    ]..sort((a, b) => a.loggedAt.compareTo(b.loggedAt));
    final quota = WeeklyQuota.resolve(
      sessionDates: [for (final workout in programWorkouts) workout.loggedAt],
      target: snapshot.program.frequencyPerWeek,
      now: now,
    );
    final lastDay = TrainingScheduleService.addDays(today, 6);

    return _TrainSnapshot(
      recommendation: recommendation,
      quota: quota,
      trainedToday: trainedToday,
      restToday: trainedToday == null && plan.first.isRestDay,
      nextInDays: lineUp.isEmpty
          ? null
          : TrainingScheduleService.daysBetween(today, lineUp.first.date),
      nextDate: lineUp.isEmpty ? null : lineUp.first.date,
      recommendationFor: recommendationFor,
      daysAhead: [
        for (final day in plan)
          if (!day.date.isAfter(lastDay) &&
              !day.isCompleted &&
              !(day.isToday && trainedToday != null))
            day,
      ],
      metrics: HomeDashboardMetricsCalculator.build(
        recommendation: recommendation,
        trainingProgramService: _trainingProgramService,
        programType: programType,
        scheduleVariant: scheduleVariant,
        schedule: schedule,
        branchSelections: branchSelections,
        sessionItemsConfig: sessionItemsConfig,
        progressMap: _progressMap,
        progressEntries: _progressEntries,
        workouts: _pastWorkouts,
        skillTracks: _skillTracks,
        goalSkillIds: snapshot.program.goalSkillIds,
        frequencyPerWeek: snapshot.program.frequencyPerWeek,
        dayMask: dayMask,
        scheduleWindow: scheduleWindow,
        completedWorkout: trainedToday,
        now: now,
        masterySettings: masterySettings,
      ),
      now: now,
    );
  }

  Map<String, dynamic> _sessionItemsConfigFor(UserTrainingProgram program) {
    final raw = program.variationRules['session_items_v1'];
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return const {};
  }

  PastWorkout? _latestPlannedWorkout() {
    for (final workout in _pastWorkouts) {
      if (workout.affectsSchedule) return workout;
    }
    return null;
  }

  PastWorkout? _workoutForDate(DateTime date, {bool plannedOnly = false}) {
    final target = TrainingScheduleService.dateOnly(date);
    for (final workout in _pastWorkouts) {
      if (plannedOnly && !workout.affectsSchedule) continue;
      if (TrainingScheduleService.dateOnly(workout.loggedAt)
          .isAtSameMomentAs(target)) {
        return workout;
      }
    }
    return null;
  }

  /// The tips point at the exercises and at Edit, so they wait for the
  /// lock dock to be gone: under it the page is dimmed and inert.
  TrainTip? _visibleTip(BuildContext context) {
    final membership = MembershipScope.maybeOf(context);
    return membership == null || membership.locked ? null : _tip;
  }

  void _onTipRead(TrainTip tip) {
    setState(() => _tip = TrainTipsService.after(tip));
    final userId = AuthService().currentUser?.id;
    if (userId == null) return;
    _trainTipsService.advance(userId, tip).catchError((Object error) {
      debugPrint('Failed to keep the Train tip: $error');
      return null;
    });
  }

  /// The user opened Edit or started the workout with a tip still up: they
  /// are past needing them, so the tips do not come back.
  void _endTips() {
    if (_tip == null) return;
    setState(() => _tip = null);
    final userId = AuthService().currentUser?.id;
    if (userId == null) return;
    _trainTipsService.finish(userId).catchError((Object error) {
      debugPrint('Failed to end the Train tips: $error');
    });
  }

  /// The day's own editor, the one the Program tab opens: every edit saves
  /// itself, and the day is read again on the way back.
  Future<void> _openWorkoutEditor(TrainingSessionType sessionType) async {
    final userId = AuthService().currentUser?.id;
    final logic = _logicSnapshot;
    if (userId == null || logic == null) return;
    _endTips();
    AnalyticsService.capture('train_edit_opened', properties: {
      'session_type': sessionType.dbValue,
    });
    final branchSelections = {
      ..._trainingProgramService.defaultBranchSelections(),
      ...logic.branchSelections,
      ..._trainingProgramService.laneSelectionsFromTracks(_skillTracks),
    };
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProgramWorkoutEditorView(
          sessionType: sessionType,
          programType: logic.program.programType,
          branchSelections: branchSelections,
          progressMap: _progressMap,
          sessionItemsConfig: _sessionItemsConfigFor(logic.program),
          equipment: programEquipment(logic.program.variationRules),
          skillTracks: _skillTracks,
          onSave: (config) => _trainingProgramStoreService.updateProgramLogic(
            userId: userId,
            programType: logic.program.programType,
            branchSelections: branchSelections,
            repGoalProfile: logic.repGoalProfile,
            sessionItemsConfig: config,
          ),
        ),
      ),
    );
    if (mounted) await _loadHomeData();
  }

  Future<void> _startWorkout(DailyTrainingRecommendation recommendation) async {
    final openedAt = _devClockService.now();
    // SessionOverviewView is stateless, so its screen view is captured here;
    // LiveWorkoutView reports its own.
    if (recommendation.isRestDay) AnalyticsService.screen('session_overview');
    // The workout flow takes over the whole screen, above the tab bar.
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(
        builder: (_) => recommendation.isRestDay
            ? SessionOverviewView(recommendation: recommendation)
            : LiveWorkoutView(recommendation: recommendation),
      ),
    );
    // A saved workout already re-read the tab and brought it back to today,
    // from the finish screen. Anything else that happened in there — a
    // discarded session, a rest-day overview — still deserves a re-read.
    final finished = _pastWorkouts.any(
      (workout) => workout.loggedAt.isAfter(openedAt),
    );
    if (!finished) await _loadHomeData();
  }

  /// The program session ready to be started, by name — what a quick
  /// session's intro promises is untouched — or null once today's is
  /// logged or the week is complete.
  String? _plannedTodayTitle(_TrainSnapshot snapshot) {
    if (snapshot.trainedToday != null || snapshot.quota.isComplete) {
      return null;
    }
    return snapshot.metrics.today.sessionTitle;
  }

  /// A quick session's intro, over the whole screen.
  Future<void> _openSession(
    _TrainSnapshot snapshot,
    QuickSession session,
  ) {
    return showQuickSessionIntro(
      context,
      session: session,
      plannedToday: _plannedTodayTitle(snapshot),
      source: 'train',
    );
  }

  /// "See all": every quick session, and the blank workout under them. It
  /// stays inside the tab, under the tab bar.
  Future<void> _openSessions(_TrainSnapshot snapshot) async {
    AnalyticsService.screen('quick_sessions');
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => QuickSessionsView(
          plannedToday: _plannedTodayTitle(snapshot),
          onBlankWorkout: () => _startBlankWorkout(snapshot.recommendation),
        ),
      ),
    );
    // A workout may have been logged from there — re-fetch.
    await _loadHomeData();
  }

  /// An empty workout to fill in as it goes. It runs above the tab bar, as
  /// every workout does, and never moves the program's schedule.
  Future<void> _startBlankWorkout(DailyTrainingRecommendation recommendation) {
    final sessionType = recommendation.sessionType == TrainingSessionType.rest
        ? TrainingSessionType.fullBody
        : recommendation.sessionType;
    AnalyticsService.capture('blank_workout_started', properties: {
      'source': 'sessions',
    });
    return Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(
        builder: (_) => LiveWorkoutView(
          recommendation: DailyTrainingRecommendation(
            programType: recommendation.programType,
            sessionType: sessionType,
            sessionLabel: 'Blank Workout',
            isRestDay: false,
            items: const [],
            affectsSchedule: false,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _loading ? null : _buildSnapshot();

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        bottom: false,
        child: _loading || _refreshingAfterWorkout
            ? const Center(child: LoadingIndicator())
            // No day to draw: the read failed, or came back without the
            // program the entry gate saw — either way, Retry.
            : snapshot == null
                ? _LoadFailedState(onRetry: _retryLoad)
                : _buildTab(snapshot),
      ),
    );
  }

  /// The tab: how the week stands across the top, then the next session
  /// in its card, then the quick sessions. One scrolling page with nothing
  /// pinned — the session's actions live in its card.
  Widget _buildTab(_TrainSnapshot snapshot) {
    if (!QuickSessions.enabled) return _buildDayPage(snapshot);
    // No pull-to-refresh: the tab re-reads itself after every workout and
    // every edit.
    return SingleChildScrollView(
      // Attached to the shell's per-tab controller, so re-tapping the tab
      // scrolls back to the top.
      primary: true,
      padding: EdgeInsets.only(top: 4, bottom: _tabBarInset + _tabBarGap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: WeekHeader(
              quota: snapshot.quota,
              onOpenSchedule: () => _openScheduleSheet(snapshot),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
            child: _weekCard(snapshot),
          ),
          QuickSessionsSection(
            sessions: QuickSessions.featured,
            onOpen: (session) => _openSession(snapshot, session),
            onSeeAll: () => _openSessions(snapshot),
          ),
        ],
      ),
    );
  }

  /// The tab with nothing under the program's day: the week's line across
  /// the top, a hairline, and the day given the rest of the page — no
  /// card, its one action sitting just above the tab bar.
  Widget _buildDayPage(_TrainSnapshot snapshot) {
    return Padding(
      padding: EdgeInsets.only(top: 4, bottom: _tabBarInset + _tabBarGap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: WeekHeader(
              quota: snapshot.quota,
              onOpenSchedule: () => _openScheduleSheet(snapshot),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: Divider(height: 1, thickness: 1, color: AppColors.divider),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
              child: _dayPage(snapshot),
            ),
          ),
        ],
      ),
    );
  }

  /// The day, on the page: the same states the card has, in the same
  /// order of precedence.
  Widget _dayPage(_TrainSnapshot snapshot) {
    final trained = snapshot.trainedToday;
    final nextTitle = snapshot.metrics.today.sessionTitle;

    if (trained != null) {
      final count = _exerciseCount(trained.exercises.length);
      return TrainDayPage(
        body: TrainDayDone(
          title: 'Done for today',
          line: trained.title.isEmpty ? count : '${trained.title}, $count',
        ),
        action: TrainDayButton(
          label: 'View workout',
          quiet: true,
          onTap: () => _openPastWorkout(trained),
        ),
      );
    }

    if (snapshot.restToday) {
      final days = snapshot.nextInDays;
      return TrainDayPage(
        body: RestDayView(
          contained: true,
          fill: true,
          title: 'Rest day',
          line: days == null || days < 1
              ? '$nextTitle is next'
              : days == 1
                  ? '$nextTitle is tomorrow'
                  : '$nextTitle is in $days days',
        ),
        action: TrainDayButton(
          label: 'Start today',
          quiet: true,
          onTap: () {
            AnalyticsService.capture('rest_day_started_next');
            _startWorkout(snapshot.recommendation);
          },
        ),
      );
    }

    final tip = _visibleTip(context);
    return TrainDayPage(
      body: TrainDayWorkout(
        title: nextTitle,
        // "Tuesday, 6 exercises".
        meta: '${FormaDates.weekdayLong(context, snapshot.now)}, '
            '${_exerciseCount(snapshot.metrics.today.exerciseCount)}',
        rows: _todayRows(snapshot.metrics),
        onRowTap: (row) => _openSheetExercise(ProgramSheetRow(
          exerciseId: row.exerciseId,
          name: row.name,
        )),
        onEdit: () => _openWorkoutEditor(snapshot.recommendation.sessionType),
        tip: tip,
        onTipRead: _onTipRead,
      ),
      action: TrainDayButton(
        label: 'Start',
        onTap: () {
          if (tip != null) _endTips();
          _startWorkout(snapshot.recommendation);
        },
      ),
    );
  }

  /// What the page has to keep clear at the bottom.
  ///
  /// The shell's body extends behind the floating tab bar, and Flutter
  /// already reports that bar's height as this page's bottom padding — so
  /// this is the tab bar, home indicator and all. Adding a nav-bar height on
  /// top of it (as this did) counts the bar twice and floats whatever is
  /// pinned a bar's height above where it belongs.
  double get _tabBarInset => MediaQuery.of(context).padding.bottom;

  /// Breathing room between the last thing on the page and the tab bar. The
  /// quiet text actions sit right at the bottom edge of their block, so
  /// without it they read as part of the bar rather than of the page.
  static const double _tabBarGap = 20;

  /// The card under the week: the next session and its Start, a day off
  /// with the next session still within reach, or — with nothing to
  /// start — what was done. Nothing here is ever missed; the week is the
  /// only thing being counted.
  Widget _weekCard(_TrainSnapshot snapshot) {
    final trained = snapshot.trainedToday;
    final nextTitle = snapshot.metrics.today.sessionTitle;

    if (trained != null) {
      return RestDayHeight(
        child: ProgramDayCard(
          kicker: 'TODAY',
          fillBody: true,
          body: const TrainDayDone(title: 'Done for today'),
          actions: ProgramCardActions(
            label: 'View workout',
            quiet: true,
            onPrimary: () => _openPastWorkout(trained),
          ),
        ),
      );
    }

    if (snapshot.restToday) {
      final days = snapshot.nextInDays;
      return RestDayCard(
        nextTitle: nextTitle,
        nextWhen: days == null || days < 1
            ? null
            : days == 1
                ? 'tomorrow'
                : 'in $days days',
        onStartToday: () {
          AnalyticsService.capture('rest_day_started_next');
          _startWorkout(snapshot.recommendation);
        },
      );
    }

    final rows = _todayRows(snapshot.metrics);
    return ProgramDayCard(
      kicker: 'TODAY',
      title: nextTitle,
      meta: _exerciseCount(snapshot.metrics.today.exerciseCount),
      body: ProgramPreviewList(rows: rows),
      actions: ProgramCardActions(
        label: 'Start',
        onPrimary: () => _startWorkout(snapshot.recommendation),
        onList: rows.isEmpty ? null : () => _openWorkoutSheet(snapshot),
      ),
    );
  }

  /// "7 exercises".
  String _exerciseCount(int count) =>
      '$count ${count == 1 ? 'exercise' : 'exercises'}';

  /// The whole of the next workout, numbered, with Start at the bottom.
  void _openWorkoutSheet(_TrainSnapshot snapshot, {String when = 'TODAY'}) {
    final summary = snapshot.metrics.today;
    final rows = _todayRows(snapshot.metrics);
    showProgramWorkoutSheet(
      context,
      kicker: 'YOUR PROGRAM · $when',
      title: summary.sessionTitle,
      meta: _exerciseCount(summary.exerciseCount),
      rows: [
        for (var i = 0; i < summary.plannedExercises.length; i++)
          ProgramSheetRow(
            exerciseId: summary.plannedExercises[i].exerciseId,
            name: summary.plannedExercises[i].name,
            tag: i < rows.length ? rows[i].tag : null,
          ),
      ],
      onStart: () => _startWorkout(snapshot.recommendation),
      onRowTap: _openSheetExercise,
    );
  }

  /// A workout from the schedule, previewed: what is in it, and Start.
  /// The next one in line is today's own sheet; one further on is built
  /// for its place in the program, and starting it trains that workout
  /// today — the program carries on from there. Start is always offered,
  /// a day already trained included: a second workout is the user's call,
  /// and the week counts the day once either way.
  void _openScheduledWorkout(_TrainSnapshot snapshot, PlannedScheduleDay day) {
    final today = TrainingScheduleService.dateOnly(snapshot.now);
    final when = _dayWord(day.date, today);
    if (snapshot.nextDate != null &&
        day.date.isAtSameMomentAs(snapshot.nextDate!)) {
      _openWorkoutSheet(snapshot, when: when);
      return;
    }

    final recommendation = snapshot.recommendationFor(day);
    showProgramWorkoutSheet(
      context,
      kicker: 'YOUR PROGRAM · $when',
      title: _sessionTitle(day.sessionType),
      meta: _exerciseCount(recommendation.items.length),
      rows: [
        for (final item in recommendation.items)
          ProgramSheetRow(
            exerciseId: item.exercise.id,
            name: item.exercise.name,
          ),
      ],
      onStart: () {
        AnalyticsService.capture('scheduled_workout_started_early');
        _startWorkout(recommendation);
      },
      onRowTap: _openSheetExercise,
    );
  }

  /// "TODAY", "TOMORROW", then the weekday.
  String _dayWord(DateTime date, DateTime today) {
    final distance = TrainingScheduleService.daysBetween(today, date);
    if (distance == 0) return 'TODAY';
    if (distance == 1) return 'TOMORROW';
    return FormaDates.weekdayLong(context, date).toUpperCase();
  }

  /// The rhythm from today with the user's rearrangement laid over it.
  ///
  /// Within the days the rearrangement covers, each day holds what the
  /// user put there. The days after follow on from it: the program's
  /// spacing and order resume from the last workout the rearrangement
  /// plans, as if it had been trained. With no rearrangement, or one that
  /// no longer holds, this is the rhythm unchanged.
  List<PlannedScheduleDay> _applyReorder({
    required List<PlannedScheduleDay> rhythm,
    required DateTime today,
    required String signature,
    required Map<DateTime, TrainingSessionType> completedSessions,
    required List<PlannedScheduleDay> Function(
      DateTime anchorDate,
      TrainingSessionType anchorType,
      Map<DateTime, TrainingSessionType> sessions,
    ) followOn,
  }) {
    final reorder = _scheduleReorder;
    if (reorder == null ||
        !reorder.holds(
          signature: signature,
          trainedDays: completedSessions.keys.toSet(),
          today: today,
        )) {
      return rhythm;
    }

    final last = reorder.lastWorkout;
    final after = last == null
        ? const <PlannedScheduleDay>[]
        : followOn(last.$1, last.$2, {
            ...completedSessions,
            ...reorder.workouts,
          });
    final afterByDate = {for (final day in after) day.date: day};

    return [
      for (final day in rhythm)
        if (day.isCompleted)
          day
        else if (reorder.on(day.date) case final type?)
          PlannedScheduleDay(
            date: day.date,
            sessionType: type,
            stepIndex: day.stepIndex,
            isToday: day.isToday,
          )
        else
          // Past the rearrangement: what follows on from it, shown as a
          // day still to come.
          switch (afterByDate[day.date]) {
            final follow? => PlannedScheduleDay(
                date: follow.date,
                sessionType: follow.sessionType,
                stepIndex: follow.stepIndex,
                isToday: day.isToday,
              ),
            null => day,
          },
    ];
  }

  /// "Schedule": the next seven days — workouts and the days off between
  /// them — as a list that can be rearranged. A reorder is kept as soon as
  /// it lands, and every workout opens its preview.
  void _openScheduleSheet(_TrainSnapshot snapshot) {
    AnalyticsService.capture('schedule_sheet_opened');
    final today = TrainingScheduleService.dateOnly(snapshot.now);
    final opened = snapshot.daysAhead;
    // The arrangement as it stands, kept up with each drag so a tap after
    // one opens the workout that is on that day now.
    var arranged = [for (final day in opened) day.sessionType];

    showScheduleSheet(
      context,
      days: [
        for (final day in opened)
          ScheduleSheetDay(
            label: _dayWord(day.date, today),
            name: day.isRestDay ? 'Rest day' : _sessionTitle(day.sessionType),
            isRest: day.isRestDay,
          ),
      ],
      onReorder: (order) {
        arranged = [for (final index in order) opened[index].sessionType];
        _saveScheduleReorder(opened.first.date, arranged);
      },
      onOpen: (position) {
        // Read again: a reorder has rebuilt the day this row is.
        final current = _buildSnapshot() ?? snapshot;
        final date = opened[position].date;
        for (final day in current.daysAhead) {
          if (day.date.isAtSameMomentAs(date) && !day.isRestDay) {
            _openScheduledWorkout(current, day);
            return;
          }
        }
      },
    );
  }

  /// Keeps the rearranged days and re-reads the tab against them.
  void _saveScheduleReorder(DateTime from, List<TrainingSessionType> days) {
    final logic = _logicSnapshot;
    final userId = AuthService().currentUser?.id;
    if (logic == null) return;

    final reorder = ScheduleReorder(
      from: from,
      days: days,
      signature: ScheduleReorder.signatureFor(
        programType: logic.program.programType,
        frequencyPerWeek: logic.program.frequencyPerWeek,
        dayMask: TrainingScheduleService.dayMaskFrom(
          logic.program.variationRules,
        ),
      ),
    );
    AnalyticsService.capture('schedule_reordered');
    setState(() => _scheduleReorder = reorder);
    if (userId == null) return;
    _scheduleReorderStore.save(userId, reorder).catchError((Object error) {
      debugPrint('Failed to keep the schedule order: $error');
    });
  }

  void _openSheetExercise(ProgramSheetRow row) {
    final exercise = ExerciseCatalog.findById(row.exerciseId);
    if (exercise == null) return;
    openExerciseDetailView<void>(
      context,
      exercise: exercise,
      skillCategoryId:
          exercise.skillCategoryId.isEmpty ? null : exercise.skillCategoryId,
    );
  }

  List<TodayWorkoutRow> _todayRows(HomeDashboardMetrics metrics) {
    return TodayWorkoutContent.rows(
      metrics,
      rowTags: _rowTags,
    );
  }

  Future<void> _openPastWorkout(PastWorkout workout) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PastWorkoutDetailView(workout: workout),
      ),
    );
    await _loadHomeData();
  }

  String _sessionTitle(TrainingSessionType type) {
    switch (type) {
      case TrainingSessionType.fullBody:
        return 'Full Body';
      case TrainingSessionType.push:
        return 'Push Day';
      case TrainingSessionType.pull:
        return 'Pull Day';
      case TrainingSessionType.upper:
        return 'Upper Day';
      case TrainingSessionType.lower:
        return 'Lower Day';
      case TrainingSessionType.rest:
        return 'Recovery';
    }
  }
}

/// The tab when today could not be read and there is no older day to fall
/// back on: it says so in the tab's own voice, and Retry re-runs the read.
class _LoadFailedState extends StatelessWidget {
  final VoidCallback onRetry;

  const _LoadFailedState({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 12, 22, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 10),
            child: Text('TODAY', style: monoStyle(letterSpacing: 1.6)),
          ),
          const TypeTitle(
            "Couldn't load today",
            sub: 'Your program and history did not come through. '
                'Check your connection and try again.',
          ),
          const SizedBox(height: 24),
          PillButton(label: 'Retry', onTap: onRetry, tonal: true, radius: 14),
        ],
      ),
    );
  }
}

class _TrainSnapshot {
  /// The session next in line, built as it would be trained today.
  final DailyTrainingRecommendation recommendation;
  final HomeDashboardMetrics metrics;

  /// Where the week stands against the program's session count.
  final WeeklyQuota quota;

  /// The program session logged today, if there is one.
  final PastWorkout? trainedToday;

  /// The program's rhythm has today as a day off, and nothing is logged.
  final bool restToday;

  /// How many days off the next session is in that rhythm; 0 when it is
  /// today's.
  final int? nextInDays;

  /// The day the next workout sits on in the schedule — what tells it
  /// apart from the ones after it. Null with nothing in line.
  final DateTime? nextDate;

  /// The workout a day of the schedule holds, built to be trained today.
  final DailyTrainingRecommendation Function(PlannedScheduleDay day)
      recommendationFor;

  /// The next seven days as the program's rhythm lays them out, today
  /// first: workouts and the days off between them. A suggestion — any
  /// day can be trained.
  final List<PlannedScheduleDay> daysAhead;

  final DateTime now;

  const _TrainSnapshot({
    required this.recommendation,
    required this.metrics,
    required this.quota,
    required this.trainedToday,
    required this.restToday,
    required this.nextInDays,
    required this.nextDate,
    required this.recommendationFor,
    required this.daysAhead,
    required this.now,
  });
}
