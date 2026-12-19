import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/polished.dart';
import '../../data/catalog/exercise_catalog.dart';
import '../../data/catalog/skill_category_catalog.dart';
import '../../data/models/equipment_model.dart';
import '../../data/models/exercise_model.dart';
import '../../data/models/exercise_progress_model.dart';
import '../../data/models/skill_category_model.dart';
import '../../data/models/skill_track_model.dart';
import '../../data/models/training_program_model.dart';
import '../../data/services/analytics_service.dart';
import '../../data/services/auth_service.dart';
import '../../data/services/exercise_progression_service.dart';
import '../../data/services/exercise_log_service.dart';
import '../../data/services/program_start_service.dart';
import '../../data/services/user_profile_service.dart';
import '../../data/services/progress_service.dart';
import '../../data/services/skill_track_service.dart';
import '../../data/services/training_program_service.dart';
import '../../data/services/training_schedule_service.dart';
import '../exercises/exercise_picker_view.dart';
import 'equipment_picker.dart';
import 'program_balance.dart';
import 'program_balance_view.dart';
import 'program_day_items.dart';
import 'program_faq.dart';
import 'program_week_strip.dart';
import 'program_workout_editor_view.dart';

class ProgramOverviewView extends StatefulWidget {
  final TrainingProgramLogicSnapshot initialLogic;
  final Map<String, ExerciseStatus> progressMap;
  final Future<TrainingProgramLogicSnapshot> Function({
    required TrainingProgramType programType,
    required Map<TrainingTrack, String> branchSelections,
    required RepGoalProfile repGoalProfile,
    required Map<String, dynamic> sessionItemsConfig,
    int? frequencyPerWeek,
    Map<String, dynamic>? setupAnswers,
  }) onSave;

  const ProgramOverviewView({
    super.key,
    required this.initialLogic,
    required this.progressMap,
    required this.onSave,
  });

  @override
  State<ProgramOverviewView> createState() => _ProgramOverviewViewState();
}

class _ProgramOverviewViewState extends State<ProgramOverviewView> {
  final _programService = TrainingProgramService();
  final _skillTrackService = SkillTrackService();

  /// The program as the page shows it. A change is shown the moment it is
  /// made, ahead of its save: see [_saveLogic].
  late TrainingProgramLogicSnapshot _logic;

  /// The program as the server last confirmed it — what the page goes back
  /// to when a save fails.
  late TrainingProgramLogicSnapshot _confirmed;

  /// Saves run one after another, in the order the changes were made.
  Future<void> _saveChain = Future.value();

  /// Counts the saves started. Only the newest may put its answer, or its
  /// failure, on the page: an older one would undo a change made since.
  int _saveSeq = 0;

  /// Skills-as-tracks state, loaded here so the tab reflects adds/pauses
  /// immediately. Status edits from the adjust sheet land in
  /// [_progressOverrides] on top of the read-only widget.progressMap.
  List<SkillTrack> _skillTracks = const [];
  final Map<String, ExerciseStatus> _progressOverrides = {};

  /// Temporarily hides the "Skill tracks" section from the Program tab. The
  /// tracks themselves still load — sessions and lane selections depend on
  /// them — only the UI is off.
  final bool _showSkillTracksSection = false;

  Map<String, ExerciseStatus> get _progress => {
        ...widget.progressMap,
        ..._progressOverrides,
      };

  @override
  void initState() {
    super.initState();
    _logic = widget.initialLogic;
    _confirmed = widget.initialLogic;
    _loadSkillTracks();
  }

  Future<void> _loadSkillTracks() async {
    final userId = AuthService().currentUser?.id;
    if (userId == null) return;

    try {
      final tracks = await _skillTrackService.getOrSeed(
        userId,
        laneSelections: _branchSelections,
        goalSkillIds: _logic.program.setupGoalIds,
      );
      if (!mounted) return;
      setState(() => _skillTracks = tracks);
    } catch (error, stackTrace) {
      debugPrint('Failed to load skill tracks: $error\n$stackTrace');
    }
  }

  Map<String, dynamic> get _sessionItemsConfig {
    final raw = _logic.program.variationRules['session_items_v1'];
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return const {};
  }

  Map<String, dynamic> get _setupAnswers {
    final raw = _logic.program.variationRules['program_setup_v1'];
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return const {};
  }

  int get _trainingDaysPerWeek => _dayMask.where((day) => day == 1).length;

  /// The week as the user laid it out, falling back to the template for their
  /// session count while they have never touched the calendar.
  List<int> get _dayMask => TrainingScheduleService().weekTemplateFor(
        _logic.program.frequencyPerWeek,
        dayMask: TrainingScheduleService.normalizeDayMask(
          _setupAnswers['training_days'],
        ),
      );

  Map<TrainingTrack, String> get _branchSelections => {
        ..._programService.defaultBranchSelections(),
        ..._logic.branchSelections,
        // Lane-keyed view of the skill tracks for lane-based consumers
        // (the day editor).
        ..._programService.laneSelectionsFromTracks(_skillTracks),
      };

  List<TrainingSessionType> _weekPlan(
      List<int> mask, TrainingProgramType type) {
    return TrainingScheduleService().cycleFor(
      programType: type,
      frequencyPerWeek: mask.where((day) => day == 1).length,
      dayMask: mask,
    );
  }

  Future<void> _saveLogic({
    TrainingProgramType? programType,
    Map<String, dynamic>? sessionItemsConfig,
    int? frequencyPerWeek,
    Map<String, dynamic>? setupAnswers,
  }) async {
    final type = programType ?? _logic.program.programType;
    final branchSelections = _branchSelections;
    final repGoalProfile = _logic.repGoalProfile;
    final config = sessionItemsConfig ?? _sessionItemsConfig;

    // The page shows the change now and saves behind it. Everything it
    // draws from the program can be worked out here, so there is nothing
    // to wait for; the server's own copy replaces this one when it lands.
    final program = _logic.program;
    final shown = TrainingProgramLogicSnapshot(
      program: UserTrainingProgram(
        id: program.id,
        userId: program.userId,
        programType: type,
        scheduleVariant: program.scheduleVariant,
        frequencyPerWeek: frequencyPerWeek ?? program.frequencyPerWeek,
        variationRules: {
          ...program.variationRules,
          'session_items_v1': config,
          if (setupAnswers != null) 'program_setup_v1': setupAnswers,
        },
        isActive: program.isActive,
        goalSkillIds: program.goalSkillIds,
      ),
      state: _logic.state,
      branchSelections: _logic.branchSelections,
      repGoalProfile: repGoalProfile,
      masteryTargets: _logic.masteryTargets,
    );
    final seq = ++_saveSeq;
    if (mounted) {
      setState(() => _logic = shown);
    } else {
      _logic = shown;
    }

    final save = _saveChain.then(
      (_) => widget.onSave(
        programType: type,
        branchSelections: branchSelections,
        repGoalProfile: repGoalProfile,
        sessionItemsConfig: config,
        frequencyPerWeek: frequencyPerWeek,
        setupAnswers: setupAnswers,
      ),
    );
    _saveChain = save.then<void>((_) {}, onError: (_) {});

    try {
      final updated = await save;
      _confirmed = updated;
      if (seq == _saveSeq) {
        if (mounted) {
          setState(() => _logic = updated);
        } else {
          _logic = updated;
        }
      }
    } catch (_) {
      // Back to what the server has. A newer change is left on the page:
      // its own save carries this one's values too, and answers for both.
      if (seq == _saveSeq) {
        if (mounted) {
          setState(() => _logic = _confirmed);
        } else {
          _logic = _confirmed;
        }
      }
      rethrow;
    }
  }

  /// Saves a setting picked on this page: frequency, split, equipment. The
  /// row already shows the pick; if the save fails it goes back to what it
  /// was and the page says so, with a way to try again. False when the
  /// save did not land.
  Future<bool> _saveSetting({
    TrainingProgramType? programType,
    Map<String, dynamic>? sessionItemsConfig,
    int? frequencyPerWeek,
    Map<String, dynamic>? setupAnswers,
  }) async {
    try {
      await _saveLogic(
        programType: programType,
        sessionItemsConfig: sessionItemsConfig,
        frequencyPerWeek: frequencyPerWeek,
        setupAnswers: setupAnswers,
      );
      return true;
    } catch (error, stackTrace) {
      debugPrint('Failed to save the program setting: $error\n$stackTrace');
      if (!mounted) return false;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: const Text(
              "Couldn't save that. Check your connection and try again.",
            ),
            action: SnackBarAction(
              label: 'Retry',
              onPressed: () => _saveSetting(
                programType: programType,
                sessionItemsConfig: sessionItemsConfig,
                frequencyPerWeek: frequencyPerWeek,
                setupAnswers: setupAnswers,
              ),
            ),
          ),
        );
      return false;
    }
  }

  Future<void> _openWorkoutEditor(TrainingSessionType sessionType) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProgramWorkoutEditorView(
          sessionType: sessionType,
          programType: _logic.program.programType,
          branchSelections: _branchSelections,
          // _progress, not widget.progressMap: an adjustment made in the
          // sheet or on the wheel must reach the editor's day immediately.
          progressMap: _progress,
          sessionItemsConfig: _sessionItemsConfig,
          equipment: _equipment,
          skillTracks: _skillTracks,
          onSave: (config) => _saveLogic(sessionItemsConfig: config),
        ),
      ),
    );
    if (!mounted) return;
    // A progression taken off the list has paused its tree; the Skill
    // trees card reads the tracks, so it re-reads them.
    await _loadSkillTracks();
  }

  Future<void> _openDaysSheet({bool fromBalance = false}) async {
    final days = await showModalBottomSheet<int>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (_) => _DaysSheet(current: _trainingDaysPerWeek),
    );

    if (days == null || !mounted) return;

    // Only the count is the user's to set. Which days it lands on is
    // theirs week by week, so a layout stored by an older version goes:
    // the program falls back to the template for the new count.
    final setup = {..._setupAnswers}..remove('training_days');
    final saved = await _saveSetting(
      frequencyPerWeek: days,
      setupAnswers: {...setup, 'days_per_week': days},
    );
    if (!saved) return;
    AnalyticsService.capture('program_schedule_changed', properties: {
      'days_per_week': days,
      if (fromBalance) 'source': 'program_balance',
    });
  }

  Future<void> _openSplitSheet({bool fromBalance = false}) async {
    final picked = await showModalBottomSheet<TrainingProgramType>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (_) => _SplitSheet(current: _logic.program.programType),
    );

    if (picked == null || picked == _logic.program.programType || !mounted) {
      return;
    }

    // Changing the split rebuilds every day plan from the defaults for the
    // new split — an empty config makes the service fall back to them.
    final previous = _logic.program.programType;
    final saved = await _saveSetting(
      programType: picked,
      sessionItemsConfig: const {},
      setupAnswers: {..._setupAnswers, 'split': picked.dbValue},
    );
    if (!saved) return;
    AnalyticsService.capture('program_split_changed', properties: {
      'split': picked.dbValue,
      'previous_split': previous.dbValue,
      if (fromBalance) 'source': 'program_balance',
    });
  }

  Future<void> _openEquipmentSheet() async {
    final picked = await showModalBottomSheet<EquipmentAnswer>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (_) => _EquipmentSheet(current: _equipment),
    );

    if (picked == null || picked == _equipment || !mounted) return;

    // The trees the new answer would start differently, among those the
    // user has not trained yet. It takes two reads to work out, so it runs
    // beside the save rather than ahead of it: the Equipment row shows the
    // pick at once. Applied only once the answer itself is saved.
    final planning = _replanForEquipment(picked);
    final saved = await _saveSetting(
      // The keys travel together: 'equipment' and 'equipment_items' are the
      // answer itself, 'has_gym' the derived can-load-a-bar flag every
      // planner reads.
      setupAnswers: {
        ..._setupAnswers,
        ...picked.toSetupAnswers(),
      },
    );
    final replan = await planning;
    if (!saved || !mounted) return;
    if (replan != null && replan.branches.isNotEmpty) {
      await _applyReplan(replan);
      if (!mounted) return;
      // Trees re-planned is news the Equipment row cannot show; a plain
      // change of equipment is not.
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Equipment updated — ${replan.branches.length} '
              'tree${replan.branches.length == 1 ? '' : 's'} re-planned',
            ),
          ),
        );
    }
    AnalyticsService.capture('program_equipment_changed', properties: {
      'equipment': picked.kind.dbValue,
      'equipment_items': picked.itemIds,
      'replanned_trees': [...?replan?.branches.keys],
    });
  }

  /// Plans the program again for [equipment] and picks out the tracks the
  /// change moves: only trees the user has never logged a step of. Null
  /// when the plan could not be worked out — the answer still saves, the
  /// trees just stay where they are.
  Future<_EquipmentReplan?> _replanForEquipment(
    EquipmentAnswer equipment,
  ) async {
    final userId = AuthService().currentUser?.id;
    if (userId == null) return null;
    try {
      final logged =
          await ExerciseLogService().loggedProgressionExerciseIds(userId);
      double? bodyweightKg;
      try {
        bodyweightKg = await UserProfileService().fetchBodyweightKg(userId);
      } catch (_) {
        // The loaded rungs are placed without it; nothing else needs it.
      }
      final rawStrength = _setupAnswers['starting_strength'];
      final plan = ProgramStartPlanner.planFor(
        equipment: equipment,
        goalSkillIds: _logic.program.setupGoalIds,
        startingStrength: {
          if (rawStrength is Map)
            for (final entry in rawStrength.entries)
              entry.key as String: (entry.value as num?)?.toInt(),
        },
        bodyweightKg: bodyweightKg,
        existingProgress: _progress,
      );
      return _EquipmentReplan(
        plan: plan,
        branches: ProgramStartPlanner.replannedBranches(
          plan: plan,
          tracks: _skillTracks,
          loggedExerciseIds: logged,
        ),
      );
    } catch (error, stackTrace) {
      debugPrint('Failed to re-plan for equipment: $error\n$stackTrace');
      return null;
    }
  }

  /// Moves each re-planned track to its new branch and puts the branch at
  /// the plan's starting position; whatever the old branch had active and
  /// the new one does not hold goes inactive, so one step trains per tree.
  Future<void> _applyReplan(_EquipmentReplan replan) async {
    final userId = AuthService().currentUser?.id;
    if (userId == null) return;
    final progressService = ProgressService();
    final statusChanges = <String, ExerciseStatus>{};
    final movedTracks = <SkillTrack>[];
    try {
      for (final entry in replan.branches.entries) {
        final track = _skillTracks.firstWhere(
          (track) => track.skillCategoryId == entry.key,
        );
        final category = SkillCategoryCatalog.findById(entry.key);
        if (category == null) continue;
        await _skillTrackService.setBranch(
          userId,
          entry.key,
          branchId: entry.value,
        );
        movedTracks.add(track.copyWith(branchId: entry.value));

        final newPath = category.pathFor(entry.value);
        for (final id in newPath) {
          final desired = replan.plan.statuses[id] ?? ExerciseStatus.inactive;
          if ((_progress[id] ?? ExerciseStatus.inactive) != desired) {
            await progressService.upsert(userId, id, desired);
            statusChanges[id] = desired;
          }
        }
        for (final id in category.pathFor(track.branchId)) {
          if (!newPath.contains(id) && _progress[id] == ExerciseStatus.active) {
            await progressService.upsert(userId, id, ExerciseStatus.inactive);
            statusChanges[id] = ExerciseStatus.inactive;
          }
        }
      }
    } catch (error, stackTrace) {
      debugPrint('Failed to apply the equipment re-plan: $error\n$stackTrace');
    }
    if (!mounted) return;
    setState(() {
      _skillTracks = [
        for (final existing in _skillTracks)
          movedTracks.firstWhere(
            (moved) => moved.skillCategoryId == existing.skillCategoryId,
            orElse: () => existing,
          ),
      ];
      _progressOverrides.addAll(statusChanges);
    });
  }

  Future<void> _openAddTrackSheet() async {
    final trackedIds = {
      for (final track in _skillTracks) track.skillCategoryId,
    };
    final available = [
      for (final category in SkillCategoryCatalog.all())
        if (!trackedIds.contains(category.id) &&
            category.trainingPaths.isNotEmpty)
          category,
    ];
    if (available.isEmpty) return;

    final picked = await showModalBottomSheet<SkillCategory>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (_) => _AddTrackSheet(categories: available),
    );
    if (picked == null || !mounted) return;

    final userId = AuthService().currentUser?.id;
    if (userId == null) return;

    try {
      await _skillTrackService.upsertTrack(
        userId,
        skillCategoryId: picked.id,
        branchId: picked.defaultTrainingPathId,
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't add the skill track.")),
      );
      return;
    }
    AnalyticsService.capture('skill_track_added', properties: {
      'skill_tree_id': picked.id,
      'branch_id': picked.defaultTrainingPathId,
    });
    await _loadSkillTracks();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('${picked.title} added')));
  }

  Future<void> _openAdjustSheet(SkillTrack track) async {
    final category = SkillCategoryCatalog.findById(track.skillCategoryId);
    if (category == null) return;

    final result = await showModalBottomSheet<_AdjustTrackResult>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (_) => _AdjustTrackSheet(
        track: track,
        category: category,
        progressMap: _progress,
        masterySettings: _logic.masteryTargets,
      ),
    );
    if (result == null || !mounted) return;

    AnalyticsService.capture('skill_track_adjusted', properties: {
      'skill_tree_id': track.skillCategoryId,
      'branch_id': result.track.branchId,
      'branch_changed': result.track.branchId != track.branchId,
      'included': result.track.included,
      'included_changed': result.track.included != track.included,
      'position_changed': result.statusChanges.isNotEmpty,
      'target_changed': result.targetChanged,
      'source': 'program_tab',
    });
    setState(() {
      _skillTracks = [
        for (final existing in _skillTracks)
          existing.skillCategoryId == result.track.skillCategoryId
              ? result.track
              : existing,
      ];
      _progressOverrides.addAll(result.statusChanges);
    });
  }

  // ── Program balance ────────────────────────────────────────────────────

  /// The workouts the split takes turns through.
  List<TrainingSessionType> get _programSessions =>
      TrainingScheduleService().trainingSequenceFor(_logic.program.programType);

  List<ProgramDayItem> _dayItems(TrainingSessionType sessionType) =>
      ProgramSessionPlan.loadDay(
        service: _programService,
        sessionItemsConfig: _sessionItemsConfig,
        programType: _logic.program.programType,
        sessionType: sessionType,
        branchSelections: _branchSelections,
        progressMap: _progress,
        equipment: _equipment,
        skillTracks: _skillTracks,
      );

  /// The balance reads every workout the split takes turns through, which
  /// on one day a week is more than the week shows.
  ProgramBalance _balance() => ProgramBalance.compute(
        programType: _logic.program.programType,
        frequencyPerWeek: _trainingDaysPerWeek,
        workouts: [
          for (final sessionType in _programSessions)
            balanceWorkoutFor(sessionType, _dayItems(sessionType)),
        ],
      );

  ProgramBalanceActions get _balanceActions => ProgramBalanceActions(
        read: _balance,
        treeOffer: _treeOffer,
        addTree: _addBalanceTree,
        addAccessory: _addBalanceAccessory,
        removeExercise: _removeBalanceExercise,
        // Both sheets open on what the program has today: the card names
        // the suggestion, and the choice stays the user's.
        changeSplit: (_) => _openSplitSheet(fromBalance: true),
        changeFrequency: (_) => _openDaysSheet(fromBalance: true),
      );

  /// The workouts a movement belongs to on this split.
  List<TrainingSessionType> _sessionsFor(ExerciseCategory movement) => [
        for (final sessionType in _programSessions)
          if (TrainingProgramService.patternsForSession(sessionType)
              .contains(movement))
            sessionType,
      ];

  static String _dayNames(List<TrainingSessionType> sessions) =>
      sessions.map(programWorkoutDayName).join(' and ');

  /// The first tree that would train [movement] and is the user's to start:
  /// not running and not locked. A paused tree resumes on the branch and
  /// step it was left on.
  BalanceTreeOffer? _treeOffer(ExerciseCategory movement) {
    final sessions = _sessionsFor(movement);
    if (sessions.isEmpty) return null;

    for (final category in SkillCategoryCatalog.all()) {
      if (category.track != movement ||
          !category.isBrowsable ||
          category.trainingPaths.isEmpty ||
          category.isLockedFor(_progress)) {
        continue;
      }
      SkillTrack? track;
      for (final candidate in _skillTracks) {
        if (candidate.skillCategoryId == category.id) track = candidate;
      }
      if (track?.included ?? false) continue;

      // Equipment never withholds a tree: every tree opens on steps that
      // need none, and a paused one goes back to where it was left.
      final branchId = track?.branchId ?? category.defaultTrainingPathId;
      final start = ProgramSessionPlan.currentExerciseForPath(
        skillCategoryId: category.id,
        branchId: branchId,
        progressMap: _progress,
      );
      if (start == null) continue;

      // The workouts it joins, counted week by week through one turn of
      // the split.
      final perSession = [
        for (final sessionType in sessions)
          ProgramBalance.weeklyRuns(
            programType: _logic.program.programType,
            frequencyPerWeek: _trainingDaysPerWeek,
            sessionType: sessionType,
          ),
      ];
      final weeks = [
        for (var week = 0; week < perSession.first.length; week++)
          perSession.fold<int>(0, (sum, runs) => sum + runs[week]),
      ];
      return BalanceTreeOffer(
        skillCategoryId: category.id,
        branchId: branchId,
        title: category.title,
        startsAt: start.name,
        workouts: _dayNames(sessions),
        minPerWeek: weeks.reduce((a, b) => a < b ? a : b),
        maxPerWeek: weeks.reduce((a, b) => a > b ? a : b),
      );
    }
    return null;
  }

  /// Starts the tree. Its row needs no writing: a running tree no workout
  /// trains yet joins the workouts its movement belongs to when the day is
  /// read.
  Future<BalanceChange?> _addBalanceTree(BalanceTreeOffer offer) async {
    final userId = AuthService().currentUser?.id;
    if (userId == null) return null;

    await _skillTrackService.upsertTrack(
      userId,
      skillCategoryId: offer.skillCategoryId,
      branchId: offer.branchId,
    );
    // A tree never trained has no working step yet: the one it opens on
    // becomes it, as it would from the wheel.
    final start = ProgramSessionPlan.currentExerciseForPath(
      skillCategoryId: offer.skillCategoryId,
      branchId: offer.branchId,
      progressMap: _progress,
    );
    if (start != null &&
        (_progress[start.id] ?? ExerciseStatus.inactive) ==
            ExerciseStatus.inactive) {
      await ProgressService().upsert(userId, start.id, ExerciseStatus.active);
      _progressOverrides[start.id] = ExerciseStatus.active;
    }
    AnalyticsService.capture('skill_track_added', properties: {
      'skill_tree_id': offer.skillCategoryId,
      'branch_id': offer.branchId,
      'source': 'program_balance',
    });
    await _loadSkillTracks();

    return BalanceChange(
      message: '${offer.title} skill tree added to ${offer.workouts}',
      undo: () async {
        await _skillTrackService.setIncluded(
          userId,
          offer.skillCategoryId,
          included: false,
        );
        await _loadSkillTracks();
      },
    );
  }

  /// Opens the exercise search on [movement] and appends what is picked to
  /// the workout that movement belongs to.
  Future<BalanceChange?> _addBalanceAccessory(ExerciseCategory movement) async {
    final sessions = _sessionsFor(movement);
    final sessionType =
        sessions.isEmpty ? _programSessions.first : sessions.first;
    final items = _dayItems(sessionType);

    final picked = await Navigator.of(context).push<List<Exercise>>(
      MaterialPageRoute(
        builder: (_) => ExercisePickerView(
          excludedIds: {
            for (final item in items)
              if (item.exerciseId != null) item.exerciseId!,
          },
          progressMap: _progress,
          initialPatterns: {movement},
        ),
      ),
    );
    if (picked == null || picked.isEmpty || !mounted) return null;

    final before = _sessionItemsConfig;
    final config = Map<String, dynamic>.from(before);
    writeProgramDayConfig(
      config,
      sessionType,
      ProgramSessionPlan.serializeDay([
        ...items,
        for (final exercise in picked)
          ProgramDayItem(
            id: '${newProgramItemId()}-${exercise.id}',
            kind: ProgramDayItemKind.exercise,
            name: exercise.name,
            exerciseId: exercise.id,
          ),
      ]),
    );
    await _saveLogic(sessionItemsConfig: config);
    AnalyticsService.capture('program_balance_accessory_added', properties: {
      'movement': movement.name,
      'session_type': sessionType.dbValue,
      'exercise_ids': [for (final exercise in picked) exercise.id],
    });

    final day = programWorkoutDayName(sessionType);
    return BalanceChange(
      message: picked.length == 1
          ? '${picked.first.name} added to $day'
          : '${picked.length} exercises added to $day',
      undo: () => _saveLogic(sessionItemsConfig: before),
    );
  }

  /// Takes [exercise] out of every workout that has it. A skill tree's
  /// exercise stops its tree, the way removing it in the workout editor
  /// does: the tree pauses and its progress stays.
  Future<BalanceChange?> _removeBalanceExercise(
    ExerciseCategory movement,
    BalanceExercise exercise,
  ) async {
    final kind = exercise.source == BalanceExerciseSource.skillTree
        ? ProgramDayItemKind.progression
        : ProgramDayItemKind.exercise;
    final before = _sessionItemsConfig;
    final config = Map<String, dynamic>.from(before);
    final removedFrom = <TrainingSessionType>[];
    final removedTrees = <String>{};

    for (final sessionType in _programSessions) {
      final items = _dayItems(sessionType);
      final kept = <ProgramDayItem>[];
      for (final item in items) {
        if (item.kind == kind &&
            item.name == exercise.name &&
            balanceCategoryFor(item) == movement) {
          if (item.kind == ProgramDayItemKind.progression &&
              item.skillCategoryId != null) {
            removedTrees.add(item.skillCategoryId!);
          }
        } else {
          kept.add(item);
        }
      }
      if (kept.length == items.length) continue;
      writeProgramDayConfig(
        config,
        sessionType,
        ProgramSessionPlan.serializeDay(kept),
      );
      removedFrom.add(sessionType);
    }
    if (removedFrom.isEmpty) return null;

    // Paused before the plan is saved, as the editor does it: a plan that
    // then fails to save still reads without the tree.
    final paused = <String>{
      for (final sessionType in removedFrom)
        ..._programService
            .treesLeftBySavedDay(
              programType: _logic.program.programType,
              sessionType: sessionType,
              sessionItemsConfig: config,
              skillTracks: _skillTracks,
            )
            .where(removedTrees.contains),
    };
    final userId = AuthService().currentUser?.id;
    if (paused.isNotEmpty && userId != null) {
      for (final skillCategoryId in paused) {
        await _skillTrackService.setIncluded(
          userId,
          skillCategoryId,
          included: false,
        );
        AnalyticsService.capture('progression_stopped', properties: {
          'skill_tree_id': skillCategoryId,
          'source': 'program_balance_remove',
        });
      }
      if (mounted) {
        setState(() {
          _skillTracks = [
            for (final track in _skillTracks)
              paused.contains(track.skillCategoryId)
                  ? track.copyWith(included: false)
                  : track,
          ];
        });
      }
    }
    await _saveLogic(sessionItemsConfig: config);
    AnalyticsService.capture('program_balance_exercise_removed', properties: {
      'movement': movement.name,
      'source': exercise.source.name,
      'session_types': [for (final type in removedFrom) type.dbValue],
    });

    return BalanceChange(
      message: '${exercise.name} removed from ${_dayNames(removedFrom)}',
      undo: () async {
        if (userId != null) {
          for (final skillCategoryId in paused) {
            await _skillTrackService.setIncluded(
              userId,
              skillCategoryId,
              included: true,
            );
          }
        }
        if (paused.isNotEmpty && mounted) {
          setState(() {
            _skillTracks = [
              for (final track in _skillTracks)
                paused.contains(track.skillCategoryId)
                    ? track.copyWith(included: true)
                    : track,
            ];
          });
        }
        await _saveLogic(sessionItemsConfig: before);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final programType = _logic.program.programType;
    final weekCycle = _weekPlan(_dayMask, programType);

    // One workout per TYPE, not per day: the exercise list stays with the
    // workout, and the strip above says which days run it.
    final typeOrder = <TrainingSessionType>[];
    final daysByType = <TrainingSessionType, List<int>>{};
    for (var i = 0; i < weekCycle.length; i++) {
      final sessionType = weekCycle[i];
      if (sessionType == TrainingSessionType.rest) continue;
      daysByType.putIfAbsent(sessionType, () {
        typeOrder.add(sessionType);
        return [];
      }).add(i);
    }
    final workouts = [
      for (final sessionType in typeOrder)
        (
          sessionType: sessionType,
          weekdays: daysByType[sessionType]!,
          items: ProgramSessionPlan.loadDay(
            service: _programService,
            sessionItemsConfig: _sessionItemsConfig,
            programType: programType,
            sessionType: sessionType,
            branchSelections: _branchSelections,
            progressMap: _progress,
            equipment: _equipment,
            skillTracks: _skillTracks,
          ),
        ),
    ];
    final balance = _balance();
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          // Attached to the shell's per-tab controller, so re-tapping the tab
          // scrolls back to the top.
          primary: true,
          // The bottom padding clears the floating tab bar.
          padding: const EdgeInsets.only(bottom: 120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(22, 10, 22, 0),
                child: Text(
                  'Program',
                  style: TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                    letterSpacing: -1.02,
                    height: 1.05,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 22),
                    ProgramBalanceRow(
                      balanced: balance.isBalanced,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => ProgramBalanceView(
                            balance: balance,
                            actions: _balanceActions,
                          ),
                        ),
                      ),
                    ),
                    // The workouts are what this page is opened for, so they
                    // lead; the settings that shape them follow.
                    const _ProgramSectionLabel('Workouts', top: 28),
                    for (var i = 0; i < workouts.length; i++)
                      _WorkoutTypeRow(
                        sessionType: workouts[i].sessionType,
                        exerciseCount: workouts[i].items.length,
                        onTap: () =>
                            _openWorkoutEditor(workouts[i].sessionType),
                      ),
                    const _ProgramSectionLabel('Your program'),
                    _ProgramRow(
                      label: 'Equipment',
                      value: _equipment.shortLabel,
                      onTap: _openEquipmentSheet,
                    ),
                    _ProgramRow(
                      label: 'Frequency',
                      value: '$_trainingDaysPerWeek× a week',
                      onTap: () => _openDaysSheet(),
                    ),
                    _ProgramRow(
                      label: 'Split',
                      value: programType.label,
                      last: true,
                      onTap: () => _openSplitSheet(),
                    ),
                    if (_showSkillTracksSection) ...[
                      _ProgramSectionLabel(
                        'Skill tracks',
                        sub: 'Each skill progresses on its own — pause any '
                            'without losing progress',
                        action: 'Add',
                        onAction: _openAddTrackSheet,
                      ),
                      if (_skillTracks.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 14, bottom: 2),
                          child: Text(
                            'No skill tracks yet — add the skills you want to '
                            'train and each gets its own progression.',
                            style: TextStyle(
                              fontSize: 14,
                              color: AppColors.textSecondary,
                              height: 1.55,
                            ),
                          ),
                        )
                      else
                        for (final track in _skillTracks)
                          _SkillTrackRow(
                            track: track,
                            progressMap: _progress,
                            onTap: () => _openAdjustSheet(track),
                          ),
                    ],
                    const _ProgramSectionLabel('About the program'),
                    for (var i = 0; i < kProgramFaq.length; i++)
                      _FaqRow(
                        question: kProgramFaq[i].question,
                        last: i == kProgramFaq.length - 1,
                        onTap: () => showFaqSheet(context, kProgramFaq[i]),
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

  /// The equipment answer when program setup stored one; programs from
  /// before it map the old boolean onto the two presets.
  EquipmentAnswer get _equipment =>
      EquipmentAnswer.fromSetupAnswers(_setupAnswers);
}

/// Mono, uppercase section eyebrow — the type-led alternative to a card
/// header, with an optional subtitle and trailing action.
class _ProgramSectionLabel extends StatelessWidget {
  final String label;
  final String? sub;
  final String? action;
  final VoidCallback? onAction;

  /// Space above the label — the first section sits closer to the title.
  final double top;

  const _ProgramSectionLabel(
    this.label, {
    this.top = 34,
    this.sub,
    this.action,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: top, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  label.toUpperCase(),
                  style: const TextStyle(
                    fontFamily: 'RobotoMono',
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textMuted,
                    letterSpacing: 1.65,
                  ),
                ),
              ),
              if (action != null)
                Pressable(
                  onTap: onAction,
                  child: Text(
                    action!,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.accentPrimary,
                    ),
                  ),
                ),
            ],
          ),
          if (sub != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                sub!,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textMuted,
                  height: 1.45,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A setting is a value pair, not a headline: one compact line, label left and
/// the current value right. Deliberately a different shape from the content
/// rows below, so settings never read as progress.
class _ProgramRow extends StatelessWidget {
  final String label;
  final String value;

  /// Colours the value amber — the row is telling you something is off.
  final bool last;
  final VoidCallback onTap;

  const _ProgramRow({
    required this.label,
    required this.value,
    this.last = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          border: last
              ? null
              : const Border(bottom: BorderSide(color: AppColors.divider)),
        ),
        child: Row(
          children: [
            // The label takes what it needs and the value the rest, set
            // against the right edge — an even split left the value and its
            // chevron stranded mid-row.
            Text(
              label,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
                letterSpacing: -0.16,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: const TextStyle(
                  fontSize: 15,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            const SizedBox(width: 6),
            const Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: AppColors.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}

/// One card per workout TYPE. Tapping it edits the single exercise list
/// that every scheduled day shares — no remembering which day you're
/// editing. How often it runs is the Frequency setting's to say; the card
/// says how much is in it.
class _WorkoutTypeRow extends StatelessWidget {
  final TrainingSessionType sessionType;
  final int exerciseCount;
  final VoidCallback onTap;

  const _WorkoutTypeRow({
    required this.sessionType,
    required this.exerciseCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Pressable(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 16, 14, 16),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              ProgramTypeNode(sessionType: sessionType, size: 34),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      programWorkoutDayName(sessionType),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                        letterSpacing: -0.3,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      exerciseCount == 1
                          ? '1 exercise'
                          : '$exerciseCount exercises',
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              const Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: AppColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One "about the program" question — the answer lives in its sheet. A
/// reference link, so it is set quieter than the settings above it.
class _FaqRow extends StatelessWidget {
  final String question;
  final bool last;
  final VoidCallback onTap;

  const _FaqRow({
    required this.question,
    required this.last,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 50),
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          border: last
              ? null
              : const Border(bottom: BorderSide(color: AppColors.divider)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                question,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textPrimary,
                  letterSpacing: -0.1,
                  height: 1.3,
                ),
              ),
            ),
            const SizedBox(width: 12),
            const Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: AppColors.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}

// ── Skill tracks ────────────────────────────────────────────

class _SkillTrackRow extends StatelessWidget {
  final SkillTrack track;
  final Map<String, ExerciseStatus> progressMap;
  final VoidCallback onTap;

  const _SkillTrackRow({
    required this.track,
    required this.progressMap,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final category = SkillCategoryCatalog.findById(track.skillCategoryId);
    if (category == null) return const SizedBox.shrink();

    final current = ProgramSessionPlan.currentExerciseForPath(
      skillCategoryId: track.skillCategoryId,
      branchId: track.branchId,
      progressMap: progressMap,
    );
    final branchLabel = _trackBranchLabel(category, track.branchId);

    return Pressable(
      onTap: onTap,
      child: Container(
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: AppColors.divider)),
        ),
        padding: const EdgeInsets.symmetric(vertical: 15),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          branchLabel == null
                              ? category.title
                              : '${category.title} · $branchLabel',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: track.included
                                ? AppColors.textPrimary
                                : AppColors.textMuted,
                          ),
                        ),
                      ),
                      if (!track.included) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surface2,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: const Text(
                            'PAUSED',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textMuted,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    current == null
                        ? programPatternLabel(category.track)
                        : 'Now: ${current.name}',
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
            const SizedBox(width: 10),
            const Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: AppColors.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}

String? _trackBranchLabel(SkillCategory category, String branchId) {
  if (category.trainingPaths.length <= 1) return null;
  for (final branch in category.branches) {
    if (branch.id == branchId) return branch.label;
  }
  return branchId;
}

class _AddTrackSheet extends StatelessWidget {
  final List<SkillCategory> categories;

  const _AddTrackSheet({required this.categories});

  @override
  Widget build(BuildContext context) {
    return SheetShell(
      title: 'Add skill track',
      sub: 'Each skill progresses independently',
      expand: true,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        itemCount: categories.length,
        itemBuilder: (context, index) {
          final category = categories[index];
          return Padding(
            padding: EdgeInsets.only(top: index == 0 ? 0 : 10),
            child: Pressable(
              onTap: () => Navigator.of(context).pop(category),
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 13, 14, 13),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            category.title,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            programPatternLabel(category.track),
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.add_rounded,
                      size: 20,
                      color: AppColors.accentPrimary,
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// What the adjust sheet changed, so the host can update local state.
class _AdjustTrackResult {
  final SkillTrack track;
  final Map<String, ExerciseStatus> statusChanges;

  /// Whether the current exercise's rep/second target was rewritten.
  final bool targetChanged;

  const _AdjustTrackResult({
    required this.track,
    required this.statusChanges,
    this.targetChanged = false,
  });
}

/// Adjust Progression: change a track's branch, position (current exercise),
/// current target, or pause it — the sanctioned way to correct progression
/// state instead of deleting workout history.
class _AdjustTrackSheet extends StatefulWidget {
  final SkillTrack track;
  final SkillCategory category;
  final Map<String, ExerciseStatus> progressMap;
  final MasteryTargetSettings masterySettings;

  const _AdjustTrackSheet({
    required this.track,
    required this.category,
    required this.progressMap,
    required this.masterySettings,
  });

  @override
  State<_AdjustTrackSheet> createState() => _AdjustTrackSheetState();
}

class _AdjustTrackSheetState extends State<_AdjustTrackSheet> {
  final _progressService = ProgressService();

  late String _branchId;
  late bool _included;
  late int _position;
  Map<String, ExerciseProgress> _progressRows = const {};
  int? _targetValue; // edited per-set value for the current exercise
  bool _saving = false;

  List<String> get _path => widget.category.pathFor(_branchId);

  Exercise? get _currentExercise {
    final path = _path;
    if (path.isEmpty) return null;
    return ExerciseCatalog.findById(path[_position.clamp(0, path.length - 1)]);
  }

  @override
  void initState() {
    super.initState();
    _branchId = widget.track.branchId;
    _included = widget.track.included;
    _position = _derivedPosition();
    _loadTargets();
  }

  Future<void> _loadTargets() async {
    final userId = AuthService().currentUser?.id;
    if (userId == null) return;
    try {
      final rows = await _progressService.fetchAll(userId);
      if (!mounted) return;
      setState(() {
        _progressRows = {for (final row in rows) row.exerciseId: row};
      });
    } catch (_) {
      // Target stepper just starts from the ladder default.
    }
  }

  int _derivedPosition() {
    final path = _path;
    for (var i = 0; i < path.length; i++) {
      if (widget.progressMap[path[i]] == ExerciseStatus.active) return i;
    }
    for (var i = 0; i < path.length; i++) {
      if (!(widget.progressMap[path[i]]?.isCleared ?? false)) return i;
    }
    return path.isEmpty ? 0 : path.length - 1;
  }

  int get _effectiveTarget {
    final exercise = _currentExercise;
    if (exercise == null) return ExerciseProgressionService.initialTargetReps;
    return ExerciseProgressionService.currentTargetForExercise(
      exercise,
      progress: _progressRows[exercise.id],
      masterySettings: widget.masterySettings,
    ).value;
  }

  void _selectBranch(String branchId) {
    setState(() {
      _branchId = branchId;
      _targetValue = null;
      final path = _path;
      _position = 0;
      for (var i = 0; i < path.length; i++) {
        if (!(widget.progressMap[path[i]]?.isCleared ?? false)) {
          _position = i;
          return;
        }
      }
      _position = path.isEmpty ? 0 : path.length - 1;
    });
  }

  Future<void> _save() async {
    final userId = AuthService().currentUser?.id;
    if (userId == null || _saving) return;

    setState(() => _saving = true);
    final service = SkillTrackService();
    final statusChanges = <String, ExerciseStatus>{};

    try {
      if (_branchId != widget.track.branchId) {
        await service.setBranch(
          userId,
          widget.track.skillCategoryId,
          branchId: _branchId,
        );
      }
      if (_included != widget.track.included) {
        await service.setIncluded(
          userId,
          widget.track.skillCategoryId,
          included: _included,
        );
      }

      // Position on the path: everything before the current exercise is
      // mastered — "tap where you are" is an assessment, the same claim the
      // setup answers make — the current one is active, everything after is
      // inactive.
      final path = _path;
      for (var i = 0; i < path.length; i++) {
        final existing = widget.progressMap[path[i]] ?? ExerciseStatus.inactive;
        final desired = i < _position
            ? ExerciseStatus.mastered
            : i == _position
                ? ExerciseStatus.active
                : ExerciseStatus.inactive;
        if (existing != desired) {
          await _progressService.upsert(userId, path[i], desired);
          statusChanges[path[i]] = desired;
        }
      }

      final exercise = _currentExercise;
      var targetChanged = false;
      if (exercise != null &&
          _targetValue != null &&
          _targetValue != _effectiveTarget) {
        final sets = _progressRows[exercise.id]?.currentTargetSets ??
            ExerciseProgressionService.initialTargetSets;
        await _progressService.upsertTarget(
          userId,
          exercise.id,
          targetSets: sets,
          targetValue: _targetValue!,
        );
        targetChanged = true;
      }

      if (!mounted) return;
      Navigator.of(context).pop(
        _AdjustTrackResult(
          track: widget.track.copyWith(
            branchId: _branchId,
            included: _included,
          ),
          statusChanges: statusChanges,
          targetChanged: targetChanged,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't save the changes. Try again.")),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final path = _path;
    final exercise = _currentExercise;
    final isTimed = exercise != null &&
        ExerciseProgressionService.isTimedExercise(exercise);
    final step = isTimed
        ? ExerciseProgressionService.targetIncrementSeconds
        : ExerciseProgressionService.targetIncrementReps;
    final shownTarget = _targetValue ?? _effectiveTarget;

    return SheetShell(
      title: widget.category.title,
      sub: 'Adjust progression',
      expand: true,
      footer: PillButton(
        label: _saving ? 'Saving' : 'Save changes',
        onTap: _saving ? null : _save,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.category.trainingPaths.length > 1) ...[
              const Text(
                'BRANCH',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textMuted,
                  letterSpacing: 0.9,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final pathId in widget.category.trainingPaths.keys)
                    Pressable(
                      onTap: () => _selectBranch(pathId),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: pathId == _branchId
                              ? AppColors.accentSoft
                              : AppColors.surface,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: pathId == _branchId
                                ? AppColors.accentPrimary
                                : Colors.transparent,
                            width: 1.5,
                          ),
                        ),
                        child: Text(
                          _trackBranchLabel(widget.category, pathId) ?? pathId,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: pathId == _branchId
                                ? AppColors.accentPrimary
                                : AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 18),
            ],
            const Text(
              'PATH — TAP WHERE YOU ARE',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppColors.textMuted,
                letterSpacing: 0.9,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(15),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(
                children: [
                  for (var i = 0; i < path.length; i++)
                    _AdjustPathRow(
                      first: i == 0,
                      name: ExerciseCatalog.findById(path[i])?.name ?? path[i],
                      state: i < _position
                          ? ExerciseStatus.mastered
                          : i == _position
                              ? ExerciseStatus.active
                              : ExerciseStatus.inactive,
                      onTap: () => setState(() {
                        _position = i;
                        _targetValue = null;
                      }),
                    ),
                ],
              ),
            ),
            if (exercise != null) ...[
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Current target · ${exercise.name}',
                        maxLines: 2,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    _AdjustStepButton(
                      icon: Icons.remove_rounded,
                      onTap: shownTarget - step >= step
                          ? () =>
                              setState(() => _targetValue = shownTarget - step)
                          : null,
                    ),
                    SizedBox(
                      width: 62,
                      child: Text(
                        '3 × $shownTarget${isTimed ? 's' : ''}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    _AdjustStepButton(
                      icon: Icons.add_rounded,
                      onTap: () =>
                          setState(() => _targetValue = shownTarget + step),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(15),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _included
                          ? 'Included in your program'
                          : 'Paused — progress is kept',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  Switch(
                    value: _included,
                    activeTrackColor: AppColors.accentPrimary,
                    onChanged: (value) => setState(() => _included = value),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AdjustPathRow extends StatelessWidget {
  final bool first;
  final String name;
  final ExerciseStatus state;
  final VoidCallback onTap;

  const _AdjustPathRow({
    required this.first,
    required this.name,
    required this.state,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final dotColor = switch (state) {
      ExerciseStatus.mastered => AppColors.green,
      ExerciseStatus.active => AppColors.accentPrimary,
      ExerciseStatus.inactive => Colors.white.withValues(alpha: 0.16),
    };

    return Pressable(
      onTap: onTap,
      child: Container(
        decoration: first
            ? null
            : const BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.divider)),
              ),
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            Container(
              width: 11,
              height: 11,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: state == ExerciseStatus.inactive
                    ? Colors.transparent
                    : dotColor,
                border: state == ExerciseStatus.inactive
                    ? Border.all(color: dotColor, width: 2)
                    : null,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: state == ExerciseStatus.active
                      ? FontWeight.w700
                      : FontWeight.w600,
                  color: state == ExerciseStatus.inactive
                      ? AppColors.textMuted
                      : AppColors.textPrimary,
                ),
              ),
            ),
            if (state == ExerciseStatus.active)
              const Text(
                'CURRENT',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: AppColors.accentPrimary,
                  letterSpacing: 0.8,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _AdjustStepButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;

  const _AdjustStepButton({
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: Container(
        width: 32,
        height: 32,
        margin: const EdgeInsets.symmetric(horizontal: 3),
        decoration: const BoxDecoration(
          color: AppColors.surface2,
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Icon(
          icon,
          size: 17,
          color: onTap == null ? AppColors.textMuted : AppColors.textPrimary,
        ),
      ),
    );
  }
}

class _DaysSheet extends StatefulWidget {
  /// Sessions a week as the program stands today.
  final int current;

  const _DaysSheet({required this.current});

  @override
  State<_DaysSheet> createState() => _DaysSheetState();
}

class _DaysSheetState extends State<_DaysSheet> {
  static const _dayOptions = [1, 2, 3, 4, 5, 6, 7];

  late int _picked = widget.current;

  bool get _dirty => _picked != widget.current;

  @override
  Widget build(BuildContext context) {
    return SheetShell(
      title: 'Frequency',
      sub: 'How many times you train each week',
      footer: PillButton(
        label: _dirty ? 'Save' : 'No changes yet',
        onTap: _dirty ? () => Navigator.of(context).pop(_picked) : null,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(0, 16, 0, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Seven chips don't fit a phone width, so the row scrolls. The
            // chips size to their own text rather than a fixed height, so a
            // large text scale can't clip them.
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  for (final option in _dayOptions) ...[
                    if (option != _dayOptions.first) const SizedBox(width: 8),
                    Pressable(
                      onTap: () => setState(() => _picked = option),
                      child: Container(
                        width: 62,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color: option == _picked
                              ? AppColors.accentPrimary
                              : AppColors.surface,
                          borderRadius: BorderRadius.circular(15),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '$option',
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                color: option == _picked
                                    ? Colors.white
                                    : AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              option == 1 ? 'day' : 'days',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: option == _picked
                                    ? Colors.white.withValues(alpha: 0.8)
                                    : AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SplitSheet extends StatefulWidget {
  final TrainingProgramType current;

  const _SplitSheet({required this.current});

  @override
  State<_SplitSheet> createState() => _SplitSheetState();
}

class _SplitSheetState extends State<_SplitSheet> {
  late TrainingProgramType _picked;

  @override
  void initState() {
    super.initState();
    _picked = widget.current;
  }

  String _splitSub(TrainingProgramType type) {
    switch (type) {
      case TrainingProgramType.fullBody:
        return 'Every session trains everything';
      case TrainingProgramType.pushPull:
        return 'Alternate pushing and pulling days';
      case TrainingProgramType.upperLower:
        return 'Alternate upper and lower body days';
    }
  }

  @override
  Widget build(BuildContext context) {
    final dirty = _picked != widget.current;

    return SheetShell(
      title: 'Split',
      sub: 'How your week splits into sessions',
      footer: PillButton(
        label: dirty ? 'Save & rebuild sessions' : 'No changes yet',
        onTap: dirty ? () => Navigator.of(context).pop(_picked) : null,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: Column(
          children: [
            for (final type in TrainingProgramType.values)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _SheetRadioRow(
                  selected: _picked == type,
                  label: type.label,
                  sub: _splitSub(type),
                  onTap: () => setState(() => _picked = type),
                ),
              ),
            if (dirty)
              const Padding(
                padding: EdgeInsets.fromLTRB(2, 2, 2, 0),
                child: Text(
                  'Changing your split removes any accessory exercises '
                  'you’ve added. Your skill tree progress is saved.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textMuted,
                    height: 1.5,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// An equipment change's consequence for the trees: the plan the new
/// answer makes, and the tracks it actually moves.
class _EquipmentReplan {
  final ProgramStartPlan plan;
  final Map<String, String> branches;

  const _EquipmentReplan({required this.plan, required this.branches});
}

/// What you train with — the same three choices onboarding asks, so
/// the answer can be revised without re-running it. "Some equipment" swaps
/// the sheet to the tile grid (the back arrow returns), and Save only wakes
/// on a real change.
class _EquipmentSheet extends StatefulWidget {
  final EquipmentAnswer current;

  const _EquipmentSheet({required this.current});

  @override
  State<_EquipmentSheet> createState() => _EquipmentSheetState();
}

class _EquipmentSheetState extends State<_EquipmentSheet> {
  late SetupEquipment _kind = widget.current.kind;
  late final Set<EquipmentItem> _items = {...widget.current.items};
  bool _grid = false;

  EquipmentAnswer get _answer => _kind == SetupEquipment.some
      ? EquipmentAnswer.some(_items)
      : EquipmentAnswer(_kind);

  /// A list with nothing ticked is no answer: Save waits for a tick.
  bool get _dirty =>
      _answer != widget.current &&
      (_kind != SetupEquipment.some || _items.isNotEmpty);

  void _openGrid() {
    setState(() {
      _kind = SetupEquipment.some;
      _grid = true;
    });
  }

  /// Back out of the grid with nothing ticked and the pick is undone — the
  /// answer goes back to whatever the program had.
  void _closeGrid() {
    setState(() {
      _grid = false;
      if (_items.isEmpty) {
        _kind = widget.current.kind;
        _items.addAll(widget.current.items);
      }
    });
  }

  void _toggle(EquipmentItem item) {
    setState(() {
      if (!_items.remove(item)) _items.add(item);
    });
  }

  @override
  Widget build(BuildContext context) {
    final dirty = _dirty;
    final some = _kind == SetupEquipment.some;

    // Android's back button steps out of the grid to the sheet's first
    // page, like the back arrow, before a second press closes the sheet.
    return PopScope(
      canPop: !_grid || defaultTargetPlatform != TargetPlatform.android,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeGrid();
      },
      child: SheetShell(
        title: _grid ? 'Some equipment' : 'Equipment',
        sub: _grid
            ? 'Tick everything you can train with'
            : 'What you have to train with',
        showClose: !_grid,
        onBack: _grid ? _closeGrid : null,
        footer: _grid
            ? PillButton(
                label: equipmentDoneLabel(_items),
                onTap: _items.isEmpty ? null : _closeGrid,
              )
            : PillButton(
                label: dirty ? 'Save changes' : 'No changes yet',
                onTap: dirty ? () => Navigator.of(context).pop(_answer) : null,
              ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
          child: _grid
              ? Column(
                  children: [
                    EquipmentTileGrid(picked: _items, onToggle: _toggle),
                    if (_items.isNotEmpty &&
                        !_items.contains(EquipmentItem.pullUpBar))
                      const Padding(
                        padding: EdgeInsets.fromLTRB(2, 14, 2, 0),
                        child: Text(
                          kPullUpBarNote,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textMuted,
                            height: 1.5,
                          ),
                        ),
                      ),
                  ],
                )
              : Column(
                  children: [
                    _SheetRadioRow(
                      selected: _kind == SetupEquipment.fullGym,
                      label: 'Full gym',
                      sub: 'Pull-up bar, rings, barbells',
                      onTap: () =>
                          setState(() => _kind = SetupEquipment.fullGym),
                    ),
                    const SizedBox(height: 10),
                    _SheetRadioRow(
                      selected: _kind == SetupEquipment.none,
                      label: 'No equipment',
                      sub: 'Training at home or outdoors',
                      onTap: () => setState(() => _kind = SetupEquipment.none),
                    ),
                    const SizedBox(height: 10),
                    SomeEquipmentRow(
                      selected: some,
                      items: _items,
                      onTap: _openGrid,
                    ),
                    if (equipmentNeedsBarNote(_answer))
                      const Padding(
                        padding: EdgeInsets.fromLTRB(2, 12, 2, 0),
                        child: Text(
                          kPullUpBarNote,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textMuted,
                            height: 1.5,
                          ),
                        ),
                      ),
                    if (dirty)
                      const Padding(
                        padding: EdgeInsets.fromLTRB(2, 12, 2, 0),
                        child: Text(
                          'Trees you haven’t started yet are planned again for '
                          'the new equipment. Trees with progress keep their '
                          'path.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textMuted,
                            height: 1.5,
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

/// Radio option card used by the picker sheets.
class _SheetRadioRow extends StatelessWidget {
  final bool selected;
  final String label;
  final String sub;
  final VoidCallback onTap;

  const _SheetRadioRow({
    required this.selected,
    required this.label,
    required this.sub,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        decoration: BoxDecoration(
          color: selected ? AppColors.accentSoft : AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? AppColors.accentPrimary : Colors.transparent,
            width: 1.5,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected
                      ? AppColors.accentPrimary
                      : Colors.white.withValues(alpha: 0.14),
                  width: 2,
                ),
              ),
              alignment: Alignment.center,
              child: selected
                  ? Container(
                      width: 10,
                      height: 10,
                      decoration: const BoxDecoration(
                        color: AppColors.accentPrimary,
                        shape: BoxShape.circle,
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    sub,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
