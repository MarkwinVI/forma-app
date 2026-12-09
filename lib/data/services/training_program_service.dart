import '../catalog/exercise_catalog.dart';
import '../catalog/skill_category_catalog.dart';
import '../models/equipment_model.dart';
import '../models/exercise_model.dart';
import '../models/skill_category_model.dart';
import '../models/skill_track_model.dart';
import '../models/training_program_model.dart';
import 'training_schedule_service.dart';

class TrainingBranchOption {
  final String id;
  final TrainingTrack track;
  final ExerciseCategory sourceCategory;
  final String sourceSkillCategoryId;
  final String trainingPathId;
  final String title;
  final String subtitle;
  final String rationale;
  final List<String> exerciseIds;

  const TrainingBranchOption({
    required this.id,
    required this.track,
    required this.sourceCategory,
    required this.sourceSkillCategoryId,
    required this.trainingPathId,
    required this.title,
    required this.subtitle,
    required this.rationale,
    required this.exerciseIds,
  });
}

class TrainingProgramService {
  /// Which branch each goal-skill option (program setup / goal sheet ids)
  /// points at, as branch-option ids. Used to pick the initial branch at
  /// program creation and to resolve forks after mastery. Goals without a
  /// lane branch (e.g. 'muscleup') are absent.
  static const Map<String, String> goalBranchIds = {
    'weighted': 'pullups:weighted',
    'highpull': 'pullups:close_grip',
    'lsitpull': 'pullups:l_sit',
    'oap': 'pullups:one_arm',
    'wrow': 'rows:weighted',
    'oarow': 'rows:one_arm',
    'frontlever': 'rows:front_lever',
    'ringpu': 'pushups:rings',
    'oapu': 'pushups:one_arm',
    'planchepu': 'pushups:planche',
    'wdip': 'dips:weighted',
    'ringdip': 'dips:rings',
    'pistol': 'squat:pistol',
    'shrimp': 'squat:shrimp',
    'lsit': 'core:l_sit',
    'hspu': 'handstand_pushups:main',
    'planche': 'pushups:planche',
  };

  /// Goal options whose tree is gated: picking them means nothing until the
  /// foundation behind them is finished.
  static const Map<String, String> goalSkillCategoryIds = {
    'hspu': SkillCategoryCatalog.handstandPushupsId,
    'planche': SkillCategoryCatalog.plancheId,
    'muscleup': SkillCategoryCatalog.muscleUpId,
  };

  /// The unmet requirement standing in front of a goal option, if any.
  static SkillCategoryUnlockRequirement? lockedGoal(
    String goalId,
    Map<String, ExerciseStatus> progressMap,
  ) {
    final categoryId = goalSkillCategoryIds[goalId];
    if (categoryId == null) return null;
    final category = SkillCategoryCatalog.findById(categoryId);
    if (category == null || !category.isLockedFor(progressMap)) return null;
    return category.unlockRequirement;
  }

  static final Map<TrainingTrack, String> _defaultBranchIds = {
    TrainingTrack.skillWork: '${SkillCategoryCatalog.coreId}:l_sit',
    // Dips, not handstand pushups: the HSPU tree is locked behind the
    // pushup foundation, so it can never be where a program starts.
    TrainingTrack.verticalPush: '${SkillCategoryCatalog.dipsId}:weighted',
    TrainingTrack.horizontalPush: '${SkillCategoryCatalog.pushupsId}:planche',
    TrainingTrack.verticalPull: '${SkillCategoryCatalog.pullupsId}:weighted',
    TrainingTrack.horizontalPull: '${SkillCategoryCatalog.rowsId}:front_lever',
    TrainingTrack.core: '${SkillCategoryCatalog.coreId}:l_sit',
    TrainingTrack.squat: '${SkillCategoryCatalog.squatId}:pistol',
    TrainingTrack.hinge: 'hinge:nordic_curls',
  };

  DailyTrainingRecommendation buildToday({
    required Map<String, ExerciseStatus> progressMap,
    TrainingProgramType programType = TrainingProgramType.fullBody,
    TrainingSessionType? sessionType,
    Map<TrainingTrack, String> branchSelections = const {},
    Map<String, dynamic> sessionItemsConfig = const {},
    List<SkillTrack> skillTracks = const [],
    EquipmentAnswer equipment = EquipmentAnswer.fullGym,
    DateTime? plannedDate,
    int? plannedStepIndex,
    bool affectsSchedule = true,
  }) {
    // Skills-as-tracks: when the user has skill tracks and no custom day
    // plan, sessions are built from the included tracks (any number per
    // movement pattern) instead of the 8 fixed lanes.
    if (skillTracks.any((track) => track.included)) {
      final currentSessionType =
          sessionType ?? _defaultSessionTypeFor(programType);
      final configuredItems = currentSessionType == TrainingSessionType.rest
          ? const <TrainingRecommendationItem>[]
          : _buildConfiguredItems(
              sessionType: currentSessionType,
              progressMap: progressMap,
              sessionItemsConfig: sessionItemsConfig,
              programType: programType,
              skillTracks: skillTracks,
            );
      return DailyTrainingRecommendation(
        programType: programType,
        sessionType: currentSessionType,
        sessionLabel: currentSessionType.label,
        isRestDay: currentSessionType == TrainingSessionType.rest,
        items: configuredItems ??
            (currentSessionType == TrainingSessionType.rest
                ? const []
                : _buildTrackItemsForSession(
                    currentSessionType,
                    skillTracks,
                    progressMap,
                    equipment: equipment,
                  )),
        plannedDate: plannedDate,
        plannedStepIndex: plannedStepIndex,
        affectsSchedule: affectsSchedule,
      );
    }

    final selectedBranches = resolveSelectedBranches(branchSelections);

    switch (programType) {
      case TrainingProgramType.fullBody:
        final currentSessionType = sessionType ?? TrainingSessionType.fullBody;
        final configuredItems = currentSessionType == TrainingSessionType.rest
            ? const <TrainingRecommendationItem>[]
            : _buildConfiguredItems(
                sessionType: currentSessionType,
                progressMap: progressMap,
                sessionItemsConfig: sessionItemsConfig,
                programType: programType,
                skillTracks: skillTracks,
              );
        return DailyTrainingRecommendation(
          programType: programType,
          sessionType: currentSessionType,
          sessionLabel: currentSessionType.label,
          isRestDay: currentSessionType == TrainingSessionType.rest,
          items: configuredItems ??
              (currentSessionType == TrainingSessionType.rest
                  ? const []
                  : _buildItems(
                      _fullBodyBranches(selectedBranches),
                      progressMap,
                    )),
          plannedDate: plannedDate,
          plannedStepIndex: plannedStepIndex,
          affectsSchedule: affectsSchedule,
        );
      case TrainingProgramType.pushPull:
        final currentSessionType = sessionType ?? TrainingSessionType.push;
        final configuredItems = currentSessionType == TrainingSessionType.rest
            ? const <TrainingRecommendationItem>[]
            : _buildConfiguredItems(
                sessionType: currentSessionType,
                progressMap: progressMap,
                sessionItemsConfig: sessionItemsConfig,
                programType: programType,
                skillTracks: skillTracks,
              );
        return DailyTrainingRecommendation(
          programType: programType,
          sessionType: currentSessionType,
          sessionLabel: currentSessionType.label,
          isRestDay: currentSessionType == TrainingSessionType.rest,
          items: configuredItems ??
              _buildPushPullItems(
                currentSessionType,
                progressMap,
                selectedBranches,
              ),
          plannedDate: plannedDate,
          plannedStepIndex: plannedStepIndex,
          affectsSchedule: affectsSchedule,
        );
      case TrainingProgramType.upperLower:
        final currentSessionType = sessionType ?? TrainingSessionType.upper;
        final configuredItems = currentSessionType == TrainingSessionType.rest
            ? const <TrainingRecommendationItem>[]
            : _buildConfiguredItems(
                sessionType: currentSessionType,
                progressMap: progressMap,
                sessionItemsConfig: sessionItemsConfig,
                programType: programType,
                skillTracks: skillTracks,
              );
        return DailyTrainingRecommendation(
          programType: programType,
          sessionType: currentSessionType,
          sessionLabel: currentSessionType.label,
          isRestDay: currentSessionType == TrainingSessionType.rest,
          items: configuredItems ??
              _buildUpperLowerItems(
                currentSessionType,
                progressMap,
                selectedBranches,
              ),
          plannedDate: plannedDate,
          plannedStepIndex: plannedStepIndex,
          affectsSchedule: affectsSchedule,
        );
    }
  }

  List<TrainingRecommendationItem>? _buildConfiguredItems({
    required TrainingSessionType sessionType,
    required Map<String, ExerciseStatus> progressMap,
    required Map<String, dynamic> sessionItemsConfig,
    required TrainingProgramType programType,
    required List<SkillTrack> skillTracks,
  }) {
    final sessionMap = reconciledDayConfig(
      programType: programType,
      sessionType: sessionType,
      sessionItemsConfig: sessionItemsConfig,
      skillTracks: skillTracks,
      progressMap: progressMap,
    );
    if (sessionMap == null) return null;
    final items = <TrainingRecommendationItem>[];

    for (final component in _dayComponents) {
      final rawItems = sessionMap[component];
      if (rawItems is! List) continue;

      for (final rawItem in rawItems.whereType<Map>()) {
        final configuredItem = _configuredRecommendationItem(
          component: component,
          rawItem: Map<String, dynamic>.from(rawItem),
          progressMap: progressMap,
          skillTracks: skillTracks,
        );
        if (configuredItem != null) {
          items.add(configuredItem);
        }
      }
    }

    return items;
  }

  static const List<String> _dayComponents = [
    'warmup',
    'skill',
    'strength',
    'cooldown',
  ];

  /// The stored plan for [sessionType], read against the skill tracks so a
  /// day saved by hand and a tree started or stopped on the wheel can never
  /// disagree: a progression row of a paused tree is dropped, and a running
  /// tree that no session of the program trains any more joins the sessions
  /// its pattern belongs to, ahead of the accessories. Null when the type
  /// still runs on generated defaults, which follow the tracks already.
  Map<String, dynamic>? reconciledDayConfig({
    required TrainingProgramType programType,
    required TrainingSessionType sessionType,
    required Map<String, dynamic> sessionItemsConfig,
    required List<SkillTrack> skillTracks,
    required Map<String, ExerciseStatus> progressMap,
  }) {
    final sessionMap = programDayConfig(sessionItemsConfig, sessionType);
    if (sessionMap == null) return null;

    final paused = {
      for (final track in skillTracks)
        if (!track.included) track.skillCategoryId,
    };
    final reconciled = <String, dynamic>{...sessionMap};
    for (final component in _dayComponents) {
      final rawItems = sessionMap[component];
      if (rawItems is! List) continue;
      reconciled[component] = [
        for (final rawItem in rawItems)
          if (!paused.contains(_progressionCategoryOf(rawItem))) rawItem,
      ];
    }

    final joining = <Map<String, dynamic>>[];
    final patterns = patternsForSession(sessionType);
    for (final track in skillTracks) {
      if (!track.included) continue;
      final category = SkillCategoryCatalog.findById(track.skillCategoryId);
      if (category == null || !patterns.contains(category.track)) continue;
      final path = category.pathFor(track.branchId);
      if (path.isEmpty) continue;
      if (_configTrainsTree(reconciled, category.id)) continue;
      if (programTrainsTree(
        programType: programType,
        sessionItemsConfig: sessionItemsConfig,
        skillTracks: skillTracks,
        skillCategoryId: category.id,
      )) {
        continue;
      }

      final exercise = _pickCurrentExercise(
        _TrainingBranch(
          track: trainingTrackForPattern(category.track),
          sourceCategory: category.track,
          sourceSkillCategoryId: category.id,
          exerciseIds: path,
        ),
        progressMap,
      );
      joining.add({
        'id': 'track-${category.id}-${exercise?.id ?? track.branchId}',
        'kind': 'progression',
        'name': exercise?.name ?? category.title,
        'skill_category_id': category.id,
        'branch_id': track.branchId,
        if (exercise != null) 'exercise_id': exercise.id,
      });
    }
    if (joining.isNotEmpty) {
      final strength = [...?reconciled['strength'] as List?];
      final firstAccessory = strength.indexWhere(
        (rawItem) => _progressionCategoryOf(rawItem) == null,
      );
      strength.insertAll(
        firstAccessory < 0 ? strength.length : firstAccessory,
        joining,
      );
      reconciled['strength'] = strength;
    }
    return reconciled;
  }

  /// Whether any session of the program trains [skillCategoryId]'s
  /// progression: a saved plan that lists it, or a generated day whose
  /// patterns schedule the running track.
  bool programTrainsTree({
    required TrainingProgramType programType,
    required Map<String, dynamic> sessionItemsConfig,
    required List<SkillTrack> skillTracks,
    required String skillCategoryId,
  }) {
    final category = SkillCategoryCatalog.findById(skillCategoryId);
    final running = skillTracks.any(
      (track) => track.included && track.skillCategoryId == skillCategoryId,
    );
    for (final sessionType in trainingDaysForProgramType(programType)) {
      final sessionMap = programDayConfig(sessionItemsConfig, sessionType);
      if (sessionMap != null) {
        if (_configTrainsTree(sessionMap, skillCategoryId)) return true;
      } else if (running &&
          category != null &&
          patternsForSession(sessionType).contains(category.track)) {
        return true;
      }
    }
    return false;
  }

  /// The trees a save of [sessionType]'s plan stops training: running
  /// tracks the session schedules that the saved plan leaves out and no
  /// other session lists either. Pausing them keeps the skill wheel honest
  /// about what the program trains.
  List<String> treesLeftBySavedDay({
    required TrainingProgramType programType,
    required TrainingSessionType sessionType,
    required Map<String, dynamic> sessionItemsConfig,
    required List<SkillTrack> skillTracks,
  }) {
    final patterns = patternsForSession(sessionType);
    return [
      for (final track in skillTracks)
        if (track.included &&
            patterns.contains(
              SkillCategoryCatalog.findById(track.skillCategoryId)?.track,
            ) &&
            !programTrainsTree(
              programType: programType,
              sessionItemsConfig: sessionItemsConfig,
              skillTracks: skillTracks,
              skillCategoryId: track.skillCategoryId,
            ))
          track.skillCategoryId,
    ];
  }

  static bool _configTrainsTree(
    Map<String, dynamic> sessionMap,
    String skillCategoryId,
  ) {
    for (final component in _dayComponents) {
      final rawItems = sessionMap[component];
      if (rawItems is! List) continue;
      if (rawItems.any(
        (rawItem) => _progressionCategoryOf(rawItem) == skillCategoryId,
      )) {
        return true;
      }
    }
    return false;
  }

  /// The tree a saved row progresses, or null for an accessory.
  static String? _progressionCategoryOf(Object? rawItem) {
    if (rawItem is! Map || rawItem['kind'] != 'progression') return null;
    return rawItem['skill_category_id'] as String?;
  }

  TrainingRecommendationItem? _configuredRecommendationItem({
    required String component,
    required Map<String, dynamic> rawItem,
    required Map<String, ExerciseStatus> progressMap,
    required List<SkillTrack> skillTracks,
  }) {
    final kind = rawItem['kind'] as String? ?? 'exercise';
    final progressionPath = kind == 'progression'
        ? _pathForConfiguredProgression(rawItem, skillTracks)
        : const <String>[];
    final exercise = kind == 'progression'
        ? _exerciseForConfiguredProgression(
            rawItem,
            progressMap,
            component,
            progressionPath,
          )
        : _exerciseForConfiguredSingle(rawItem, component);
    if (exercise == null) return null;

    final sourceCategory = _sourceCategoryForConfiguredItem(
      component: component,
      rawItem: rawItem,
      exercise: exercise,
    );

    return TrainingRecommendationItem(
      track: _trackForConfiguredItem(
        component: component,
        sourceCategory: sourceCategory,
      ),
      exercise: exercise,
      status: progressMap[exercise.id] ?? ExerciseStatus.inactive,
      sourceCategory: sourceCategory,
      sourceSkillCategoryId: (rawItem['skill_category_id'] as String?) ??
          ExerciseCatalog.skillCategoryIdForExercise(exercise),
      progressionExerciseIds: progressionPath,
      // Clamped so a malformed config can't spawn an unusable set list.
      plannedSets: switch (rawItem['sets']) {
        final int sets => sets.clamp(1, 10),
        _ => null,
      },
    );
  }

  /// The route a saved progression row follows: the tree's running track
  /// decides the branch, as it does on the wheel and the Program tab. The
  /// row's own `branch_id` is only the fallback for a tree with no track,
  /// because it is written when the day is saved and goes stale the moment
  /// a jump on the wheel moves the tree to another branch — read as is, the
  /// row kept resolving on the old branch, where nothing is active any
  /// more, and the Train tab showed that branch's first unfinished step
  /// instead of the exercise just chosen.
  List<String> _pathForConfiguredProgression(
    Map<String, dynamic> rawItem,
    List<SkillTrack> skillTracks,
  ) {
    final skillCategoryId = rawItem['skill_category_id'] as String?;
    if (skillCategoryId == null) return const [];
    String? branchId;
    for (final track in skillTracks) {
      if (track.included && track.skillCategoryId == skillCategoryId) {
        branchId = track.branchId;
        break;
      }
    }
    branchId ??= rawItem['branch_id'] as String?;
    if (branchId == null) return const [];

    final category = SkillCategoryCatalog.findById(skillCategoryId);
    return category?.pathFor(branchId) ?? const <String>[];
  }

  Exercise? _exerciseForConfiguredProgression(
    Map<String, dynamic> rawItem,
    Map<String, ExerciseStatus> progressMap,
    String component,
    List<String> path,
  ) {
    final skillCategoryId = rawItem['skill_category_id'] as String?;
    if (skillCategoryId == null || path.isEmpty) return null;

    final category = SkillCategoryCatalog.findById(skillCategoryId);
    final current = _pickCurrentExercise(
      _TrainingBranch(
        track: _trackForConfiguredItem(
          component: component,
          sourceCategory: category?.track ?? ExerciseCategory.skill,
        ),
        sourceCategory: category?.track ?? ExerciseCategory.skill,
        sourceSkillCategoryId: skillCategoryId,
        exerciseIds: path,
      ),
      progressMap,
    );
    if (current == null) return null;

    return _copyExercise(
      current,
      programSection: _programSectionForComponent(component),
    );
  }

  Exercise? _exerciseForConfiguredSingle(
    Map<String, dynamic> rawItem,
    String component,
  ) {
    final exerciseId = rawItem['exercise_id'] as String?;
    final name = rawItem['name'] as String? ?? 'Exercise';
    final existing =
        exerciseId == null ? null : ExerciseCatalog.findById(exerciseId);

    if (existing != null) {
      return _copyExercise(
        existing,
        programSection: _programSectionForComponent(component),
      );
    }

    return Exercise(
      id: exerciseId ??
          "custom_${component}_${name.toLowerCase().replaceAll(' ', '_')}",
      category: ExerciseCategory.skill,
      skillCategoryId: '',
      branchId: 'main',
      name: name,
      description:
          'Custom ${component.replaceAll('cooldown', 'cool-down')} item.',
      difficulty: 1,
      treeOrder: 0,
      programSection: _programSectionForComponent(component),
    );
  }

  ExerciseCategory _sourceCategoryForConfiguredItem({
    required String component,
    required Map<String, dynamic> rawItem,
    required Exercise exercise,
  }) {
    final skillCategoryId = rawItem['skill_category_id'] as String?;
    final category = skillCategoryId == null
        ? null
        : SkillCategoryCatalog.findById(skillCategoryId);
    if (category != null) {
      return category.track;
    }
    if (component == 'warmup' || component == 'cooldown') {
      return ExerciseCategory.skill;
    }
    return exercise.category;
  }

  TrainingTrack _trackForConfiguredItem({
    required String component,
    required ExerciseCategory sourceCategory,
  }) {
    if (component == 'skill' ||
        component == 'warmup' ||
        component == 'cooldown') {
      return TrainingTrack.skillWork;
    }

    switch (sourceCategory) {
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
      case ExerciseCategory.skill:
      // Accessory work shares the lane warmups and cooldowns already use:
      // it is trained, but it is not one of the six patterns.
      case ExerciseCategory.other:
        return TrainingTrack.skillWork;
    }
  }

  ExerciseProgramSection _programSectionForComponent(String component) {
    switch (component) {
      case 'warmup':
        return ExerciseProgramSection.warmup;
      case 'skill':
        return ExerciseProgramSection.skillWork;
      case 'cooldown':
        return ExerciseProgramSection.coolDown;
      case 'strength':
      default:
        return ExerciseProgramSection.mainExercises;
    }
  }

  /// The catalog movement, placed in this part of the program. Built field by
  /// field once, this used to drop everything it did not name — a configured
  /// face pull came out unweighted, a configured hold came out counted in
  /// reps — so it goes through the model's own copy now.
  Exercise _copyExercise(
    Exercise exercise, {
    required ExerciseProgramSection programSection,
  }) =>
      exercise.copyWith(programSection: programSection);

  List<TrainingSessionType> scheduleCycleFor({
    required TrainingProgramType programType,
    String? scheduleVariant,
    int frequencyPerWeek = 3,
    List<int>? dayMask,
  }) {
    // A hand-picked week always wins over the canned variants below.
    if (TrainingScheduleService.normalizeDayMask(dayMask) != null ||
        scheduleVariant == null ||
        scheduleVariant.endsWith('_3x') ||
        scheduleVariant.contains('_rest_')) {
      return TrainingScheduleService().cycleFor(
        programType: programType,
        frequencyPerWeek: frequencyPerWeek,
        dayMask: dayMask,
      );
    }

    switch (scheduleVariant) {
      case 'push_rest_pull_rest_push_pull_rest':
        return const [
          TrainingSessionType.push,
          TrainingSessionType.rest,
          TrainingSessionType.pull,
          TrainingSessionType.rest,
          TrainingSessionType.push,
          TrainingSessionType.pull,
          TrainingSessionType.rest,
        ];
      case 'upper_rest_lower_rest_upper_lower_rest':
        return const [
          TrainingSessionType.upper,
          TrainingSessionType.rest,
          TrainingSessionType.lower,
          TrainingSessionType.rest,
          TrainingSessionType.upper,
          TrainingSessionType.lower,
          TrainingSessionType.rest,
        ];
      case 'full_body_3x':
        return const [
          TrainingSessionType.fullBody,
          TrainingSessionType.rest,
          TrainingSessionType.fullBody,
          TrainingSessionType.rest,
          TrainingSessionType.fullBody,
          TrainingSessionType.rest,
          TrainingSessionType.rest,
        ];
    }

    switch (programType) {
      case TrainingProgramType.pushPull:
        return const [
          TrainingSessionType.push,
          TrainingSessionType.rest,
          TrainingSessionType.pull,
          TrainingSessionType.rest,
          TrainingSessionType.push,
          TrainingSessionType.pull,
          TrainingSessionType.rest,
        ];
      case TrainingProgramType.upperLower:
        return const [
          TrainingSessionType.upper,
          TrainingSessionType.rest,
          TrainingSessionType.lower,
          TrainingSessionType.rest,
          TrainingSessionType.upper,
          TrainingSessionType.lower,
          TrainingSessionType.rest,
        ];
      case TrainingProgramType.fullBody:
        return const [
          TrainingSessionType.fullBody,
          TrainingSessionType.rest,
          TrainingSessionType.fullBody,
          TrainingSessionType.rest,
          TrainingSessionType.fullBody,
          TrainingSessionType.rest,
          TrainingSessionType.rest,
        ];
    }
  }

  List<TrainingSessionType> trainingDaysForProgramType(
    TrainingProgramType programType,
  ) {
    switch (programType) {
      case TrainingProgramType.fullBody:
        return const [TrainingSessionType.fullBody];
      case TrainingProgramType.pushPull:
        return const [TrainingSessionType.push, TrainingSessionType.pull];
      case TrainingProgramType.upperLower:
        return const [TrainingSessionType.upper, TrainingSessionType.lower];
    }
  }

  List<TrainingTrack> editableTracksForProgramType(
    TrainingProgramType programType,
  ) {
    switch (programType) {
      case TrainingProgramType.fullBody:
        return const [
          TrainingTrack.skillWork,
          TrainingTrack.verticalPush,
          TrainingTrack.horizontalPush,
          TrainingTrack.verticalPull,
          TrainingTrack.horizontalPull,
          TrainingTrack.core,
          TrainingTrack.squat,
          TrainingTrack.hinge,
        ];
      case TrainingProgramType.pushPull:
        return const [
          TrainingTrack.skillWork,
          TrainingTrack.horizontalPush,
          TrainingTrack.verticalPush,
          TrainingTrack.squat,
          TrainingTrack.core,
          TrainingTrack.horizontalPull,
          TrainingTrack.verticalPull,
          TrainingTrack.hinge,
        ];
      case TrainingProgramType.upperLower:
        return const [
          TrainingTrack.skillWork,
          TrainingTrack.verticalPush,
          TrainingTrack.horizontalPush,
          TrainingTrack.verticalPull,
          TrainingTrack.horizontalPull,
          TrainingTrack.squat,
          TrainingTrack.hinge,
          TrainingTrack.core,
        ];
    }
  }

  Map<TrainingTrack, String> defaultBranchSelections() =>
      Map<TrainingTrack, String>.from(_defaultBranchIds);

  static TrainingSessionType _defaultSessionTypeFor(
    TrainingProgramType programType,
  ) {
    switch (programType) {
      case TrainingProgramType.fullBody:
        return TrainingSessionType.fullBody;
      case TrainingProgramType.pushPull:
        return TrainingSessionType.push;
      case TrainingProgramType.upperLower:
        return TrainingSessionType.upper;
    }
  }

  /// Which movement patterns each session type trains, mirroring the lane
  /// day shapes. Tracks whose category pattern matches are scheduled in.
  static const Map<TrainingSessionType, Set<ExerciseCategory>>
      _sessionPatterns = {
    TrainingSessionType.fullBody: {
      ExerciseCategory.skill,
      ExerciseCategory.verticalPush,
      ExerciseCategory.horizontalPush,
      ExerciseCategory.verticalPull,
      ExerciseCategory.horizontalPull,
      ExerciseCategory.core,
      ExerciseCategory.squat,
      ExerciseCategory.hinge,
    },
    TrainingSessionType.push: {
      ExerciseCategory.skill,
      ExerciseCategory.horizontalPush,
      ExerciseCategory.verticalPush,
      ExerciseCategory.squat,
      ExerciseCategory.core,
    },
    TrainingSessionType.pull: {
      ExerciseCategory.skill,
      ExerciseCategory.horizontalPull,
      ExerciseCategory.verticalPull,
      ExerciseCategory.hinge,
    },
    TrainingSessionType.upper: {
      ExerciseCategory.skill,
      ExerciseCategory.verticalPush,
      ExerciseCategory.horizontalPush,
      ExerciseCategory.verticalPull,
      ExerciseCategory.horizontalPull,
    },
    TrainingSessionType.lower: {
      ExerciseCategory.squat,
      ExerciseCategory.hinge,
      ExerciseCategory.core,
    },
  };

  /// Which movement patterns a session type can train — what the weekly
  /// balance counts as an opportunity for a movement.
  static Set<ExerciseCategory> patternsForSession(
    TrainingSessionType sessionType,
  ) =>
      _sessionPatterns[sessionType] ?? const <ExerciseCategory>{};

  /// Presentation order for each generated workout. Full body alternates
  /// pull and push; upper alternates push and pull. Lower-body, hinge, core,
  /// and any accessories stay at the end.
  static const Map<TrainingSessionType, List<ExerciseCategory>>
      _patternOrderBySession = {
    TrainingSessionType.fullBody: [
      ExerciseCategory.skill,
      ExerciseCategory.verticalPull,
      ExerciseCategory.verticalPush,
      ExerciseCategory.horizontalPull,
      ExerciseCategory.horizontalPush,
      ExerciseCategory.squat,
      ExerciseCategory.hinge,
      ExerciseCategory.core,
    ],
    TrainingSessionType.push: [
      ExerciseCategory.skill,
      ExerciseCategory.verticalPush,
      ExerciseCategory.horizontalPush,
      ExerciseCategory.squat,
      ExerciseCategory.core,
    ],
    TrainingSessionType.pull: [
      ExerciseCategory.skill,
      ExerciseCategory.verticalPull,
      ExerciseCategory.horizontalPull,
      ExerciseCategory.hinge,
    ],
    TrainingSessionType.upper: [
      ExerciseCategory.skill,
      ExerciseCategory.verticalPush,
      ExerciseCategory.verticalPull,
      ExerciseCategory.horizontalPush,
      ExerciseCategory.horizontalPull,
    ],
    TrainingSessionType.lower: [
      ExerciseCategory.skill,
      ExerciseCategory.squat,
      ExerciseCategory.hinge,
      ExerciseCategory.core,
    ],
  };

  /// The accessory a session type ends on, as a chain: the first movement
  /// the user's equipment can do is the one, and a session gets none when
  /// nothing on its chain fits. Full-body and upper sessions carry no
  /// accessory.
  ///
  /// Push and pull end on isolation work — a lateral raise, a curl — which
  /// trains what the day's presses and pulls only assist with and is no
  /// second helping of a movement the trees already cover. A face pull or
  /// a shoulder press here doubled the day's horizontal pull or vertical
  /// push. A chain is walked by what the user owns, not by whether they
  /// train in a gym: dumbbells or a kettlebell at home get the same
  /// accessory a gym does.
  static const Map<TrainingSessionType, List<String>> _accessoryChains = {
    TrainingSessionType.push: [
      'lateral_raise_dumbbell',
      'lateral_raise_band',
    ],
    TrainingSessionType.pull: [
      'bicep_curl_dumbbell',
      'kettlebell_curl',
      'hammer_curl_band',
    ],
    TrainingSessionType.lower: [
      'standing_calf_raise',
      'single_leg_standing_calf_raise_dumbbell',
      'single_leg_kettlebell_calf_raise',
      'banded_standing_calf_raise',
    ],
  };

  /// Equipment an accessory can be done with beyond what its own entry
  /// asks for. The library has no kettlebell lateral raise, and the
  /// movement is the same with one in each hand.
  static const Map<String, Set<EquipmentItem>> _accessoryStandIns = {
    'lateral_raise_dumbbell': {EquipmentItem.kettlebell},
  };

  /// The accessory for [sessionType] given what the user trains with, or
  /// null when nothing on the chain fits.
  static Exercise? accessoryFor(
    TrainingSessionType sessionType,
    EquipmentAnswer equipment,
  ) {
    for (final id in _accessoryChains[sessionType] ?? const <String>[]) {
      final exercise = ExerciseCatalog.findById(id);
      if (exercise == null) continue;
      final standIns = _accessoryStandIns[id] ?? const <EquipmentItem>{};
      if (equipment.canDo(exercise.equipment) ||
          standIns.any(equipment.items.contains)) {
        return exercise;
      }
    }
    return null;
  }

  /// The movement lane a pattern reports as (for item labels, logging, and
  /// dashboards); tracks are scheduled by pattern, not stored by lane.
  static TrainingTrack trainingTrackForPattern(ExerciseCategory pattern) {
    switch (pattern) {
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
      case ExerciseCategory.skill:
      case ExerciseCategory.other:
        return TrainingTrack.skillWork;
    }
  }

  /// The branches a session trains under skills-as-tracks: every included
  /// track whose category pattern belongs to the session, ordered by
  /// pattern, plus the fixed hinge pair on hinge days (there is no hinge
  /// skill category yet).
  List<_TrainingBranch> _trackBranchesForSession(
    TrainingSessionType sessionType,
    List<SkillTrack> skillTracks,
  ) {
    final patterns =
        _sessionPatterns[sessionType] ?? const <ExerciseCategory>{};
    final branches = <_TrainingBranch>[];

    final patternOrder =
        _patternOrderBySession[sessionType] ?? const <ExerciseCategory>[];
    for (final pattern in patternOrder) {
      if (!patterns.contains(pattern)) continue;
      for (final track in skillTracks) {
        if (!track.included) continue;
        final category = SkillCategoryCatalog.findById(track.skillCategoryId);
        if (category == null || category.track != pattern) continue;
        final path = category.pathFor(track.branchId);
        if (path.isEmpty) continue;

        branches.add(
          _TrainingBranch(
            track: trainingTrackForPattern(pattern),
            sourceCategory: category.track,
            sourceSkillCategoryId: category.id,
            exerciseIds: path,
          ),
        );
      }
      // Programs built before the hinge slot became a track of its own have
      // no hinge row to schedule; they ran the fixed bodyweight pair, which
      // continues as the Nordic curls progression (its single-leg RDL is a
      // step of it). A program that does have one is already handled above.
      if (pattern == ExerciseCategory.hinge &&
          !skillTracks.any(
            (track) =>
                track.included &&
                track.skillCategoryId == SkillCategoryCatalog.hingeId,
          )) {
        branches.add(
          _branchFromOption(
            branchOptionsForTrack(TrainingTrack.hinge).firstWhere(
              (option) => option.trainingPathId == 'nordic_curls',
            ),
          ),
        );
      }
    }

    return branches;
  }

  List<TrainingRecommendationItem> _buildTrackItemsForSession(
    TrainingSessionType sessionType,
    List<SkillTrack> skillTracks,
    Map<String, ExerciseStatus> progressMap, {
    required EquipmentAnswer equipment,
  }) {
    final items = _buildItems(
      _trackBranchesForSession(sessionType, skillTracks),
      progressMap,
    );
    final accessory = accessoryFor(sessionType, equipment);
    if (accessory != null) {
      items.add(
        TrainingRecommendationItem(
          track: trainingTrackForPattern(accessory.category),
          exercise: accessory,
          status: progressMap[accessory.id] ?? ExerciseStatus.inactive,
          sourceCategory: accessory.category,
          sourceSkillCategoryId: '',
        ),
      );
    }
    return items;
  }

  /// The branch options for the trees the program actually trains: one per
  /// included skill track, each on its own branch. Unlike the lane-keyed
  /// views below this is lossless — two trees sharing a movement pattern
  /// (dips and handstand pushups both press vertically) each keep an option
  /// instead of one silently claiming the lane and hiding the other.
  ///
  /// This is the single source of truth for "which skill trees are active",
  /// shared by the Program tab's tree list and everything the dashboard
  /// derives from [HomeDashboardMetricsCalculator.resolveActivePathOptions].
  List<TrainingBranchOption> activeTrackOptions(List<SkillTrack> skillTracks) {
    final options = <TrainingBranchOption>[];

    for (final skillTrack in skillTracks) {
      if (!skillTrack.included) continue;
      final category =
          SkillCategoryCatalog.findById(skillTrack.skillCategoryId);
      if (category == null) continue;
      if (category.pathFor(skillTrack.branchId).isEmpty) continue;

      options.add(
        _branchOptionFromCategory(
          track: trainingTrackForPattern(category.track),
          category: category,
          pathId: skillTrack.branchId,
          rationale: '',
        ),
      );
    }

    return options;
  }

  /// Legacy-lane view of the user's skill tracks, so lane-keyed consumers
  /// (dashboards, day configs) keep working: each lane shows the first
  /// included track whose branch that lane offers. A track claims only one
  /// lane — core branches are offered by both the skill-work and core lanes,
  /// and claiming both would show the same tree twice.
  Map<TrainingTrack, String> laneSelectionsFromTracks(
    List<SkillTrack> skillTracks,
  ) {
    final selections = <TrainingTrack, String>{};
    final claimed = <String>{};

    for (final track in TrainingTrack.values) {
      for (final option in branchOptionsForTrack(track)) {
        if (claimed.contains(option.id)) continue;
        final match = skillTracks.any(
          (skillTrack) =>
              skillTrack.included &&
              '${skillTrack.skillCategoryId}:${skillTrack.branchId}' ==
                  option.id,
        );
        if (match) {
          selections[track] = option.id;
          claimed.add(option.id);
          break;
        }
      }
    }

    return selections;
  }

  /// Every branch option across all tracks — the branch universe used to
  /// resolve forks after mastery.
  List<TrainingBranchOption> allBranchOptions() {
    return [
      for (final track in TrainingTrack.values) ...branchOptionsForTrack(track),
    ];
  }

  /// Branch selections implied by the user's goal skills: each goal maps to
  /// its branch on the track that offers it. When two goals disagree about
  /// the same track, neither wins — the track keeps its default and the user
  /// decides later (a fork never picks a branch by goal order or at random).
  Map<TrainingTrack, String> branchSelectionsForGoals(
    List<String> goalSkillIds,
  ) {
    final selections = <TrainingTrack, String>{};
    final conflicted = <TrainingTrack>{};

    for (final goalId in goalSkillIds) {
      final branchId = goalBranchIds[goalId];
      if (branchId == null) continue;

      for (final track in TrainingTrack.values) {
        final matches =
            branchOptionsForTrack(track).any((option) => option.id == branchId);
        if (!matches) continue;

        final existing = selections[track];
        if (existing != null && existing != branchId) {
          conflicted.add(track);
        } else {
          selections[track] = branchId;
        }
        // A branch can be offered by more than one track (core branches sit
        // on both the skill-work and core lanes); claim only the first so
        // one goal doesn't put the same exercise in two lanes.
        break;
      }
    }

    conflicted.forEach(selections.remove);
    return selections;
  }

  List<TrainingBranchOption> branchOptionsForTrack(TrainingTrack track) {
    switch (track) {
      case TrainingTrack.skillWork:
        return [
          _branchOptionFromCategory(
            track: track,
            category: SkillCategoryCatalog.core,
            pathId: 'l_sit',
            rationale:
                'Use your opening slot to build compression and straight-arm control before heavier work.',
          ),
          _branchOptionFromCategory(
            track: track,
            category: SkillCategoryCatalog.core,
            pathId: 'leg_raises',
            rationale:
                'Bias hanging control and trunk stiffness if you want a more dynamic skill opener.',
          ),
          _branchOptionFromCategory(
            track: track,
            category: SkillCategoryCatalog.core,
            pathId: 'ab_wheel',
            rationale:
                'Turn the opener into a tension-focused skill slot when rollout strength is the main limiter.',
          ),
        ];
      case TrainingTrack.verticalPush:
        return [
          _branchOptionFromCategory(
            track: track,
            category: SkillCategoryCatalog.handstandPushups,
            pathId: 'main',
            rationale:
                'Best when your main goal is overhead pressing strength and handstand-specific control.',
          ),
          _branchOptionFromCategory(
            track: track,
            category: SkillCategoryCatalog.dips,
            pathId: 'weighted',
            rationale:
                'Best when you want a loadable vertical press that can chase heavier strength milestones.',
          ),
          _branchOptionFromCategory(
            track: track,
            category: SkillCategoryCatalog.dips,
            pathId: 'rings',
            rationale:
                'Best when shoulder stability and ring support strength matter more than absolute load.',
          ),
        ];
      case TrainingTrack.horizontalPush:
        return [
          _branchOptionFromCategory(
            track: track,
            category: SkillCategoryCatalog.pushups,
            pathId: 'one_arm',
            rationale:
                'Keep the horizontal press lane on unilateral strength and body-tension progressions.',
          ),
          _branchOptionFromCategory(
            track: track,
            category: SkillCategoryCatalog.pushups,
            pathId: 'rings',
            rationale:
                'Use this when instability and deeper pressing range are more useful than pure leverage difficulty.',
          ),
          _branchOptionFromCategory(
            track: track,
            category: SkillCategoryCatalog.pushups,
            pathId: 'planche',
            rationale:
                'Best when you want your push volume to feed directly into planche-style lean and protraction strength.',
          ),
        ];
      case TrainingTrack.verticalPull:
        return [
          _branchOptionFromCategory(
            track: track,
            category: SkillCategoryCatalog.pullups,
            pathId: 'weighted',
            rationale:
                'Use the vertical pull slot for pure strength when added load is the clearest next milestone.',
          ),
          _branchOptionFromCategory(
            track: track,
            category: SkillCategoryCatalog.pullups,
            pathId: 'close_grip',
            rationale:
                'Choose this when top-end range, sternum height, and stronger scapular depression are the priority.',
          ),
          _branchOptionFromCategory(
            track: track,
            category: SkillCategoryCatalog.pullups,
            pathId: 'one_arm',
            rationale:
                'Choose this when unilateral pulling strength is the long-term goal driving the whole branch.',
          ),
          _branchOptionFromCategory(
            track: track,
            category: SkillCategoryCatalog.pullups,
            pathId: 'l_sit',
            rationale:
                'Blend pull strength with compression if you want your vertical pull lane to stay skill-heavy.',
          ),
        ];
      case TrainingTrack.horizontalPull:
        return [
          _branchOptionFromCategory(
            track: track,
            category: SkillCategoryCatalog.rows,
            pathId: 'front_lever',
            rationale:
                'Best when row work should feed front lever body-line strength and harder torso angles.',
          ),
          _branchOptionFromCategory(
            track: track,
            category: SkillCategoryCatalog.rows,
            pathId: 'weighted',
            rationale:
                'Best when you want a clean, loadable horizontal pull progression with obvious strength checkpoints.',
          ),
          _branchOptionFromCategory(
            track: track,
            category: SkillCategoryCatalog.rows,
            pathId: 'one_arm',
            rationale:
                'Use this when unilateral back strength and anti-rotation control are the real target.',
          ),
        ];
      case TrainingTrack.core:
        return [
          _branchOptionFromCategory(
            track: track,
            category: SkillCategoryCatalog.core,
            pathId: 'ab_wheel',
            rationale:
                'Default core lane for trunk strength that supports almost every other movement pattern.',
          ),
          _branchOptionFromCategory(
            track: track,
            category: SkillCategoryCatalog.core,
            pathId: 'leg_raises',
            rationale:
                'Best when you want your core work to bias hanging control and lower-ab compression.',
          ),
          _branchOptionFromCategory(
            track: track,
            category: SkillCategoryCatalog.core,
            pathId: 'l_sit',
            rationale:
                'Best when you want the core lane to double as a visible skill goal instead of pure accessory work.',
          ),
        ];
      case TrainingTrack.squat:
        return [
          _branchOptionFromCategory(
            track: track,
            category: SkillCategoryCatalog.squat,
            pathId: 'pistol',
            rationale:
                'Use the squat lane for deep single-leg strength and balance that carries well to full-body sessions.',
          ),
          _branchOptionFromCategory(
            track: track,
            category: SkillCategoryCatalog.squat,
            pathId: 'shrimp',
            rationale:
                'Best when you want knee-flexion strength and a more closed-chain single-leg pattern.',
          ),
          _branchOptionFromCategory(
            track: track,
            category: SkillCategoryCatalog.squat,
            pathId: 'weighted',
            rationale:
                'Best with a gym and no single-leg squat goal: the barbell carries the knee-dominant slot.',
          ),
          // Legacy: the invisible one-lift tree gym programs ran before the
          // squat tree grew its weighted branch. Kept so those programs keep
          // resolving; nothing offers it anymore.
          _branchOptionFromCategory(
            track: track,
            category: SkillCategoryCatalog.barbellSquat,
            pathId: 'main',
            rationale:
                'Best with a gym and no single-leg squat goal: one loaded lift carries the knee-dominant slot.',
          ),
        ];
      case TrainingTrack.hinge:
        return [
          _branchOptionFromCategory(
            track: track,
            category: SkillCategoryCatalog.hinge,
            pathId: 'nordic_curls',
            rationale:
                'The hinge slot without a gym: hamstring strength from your own bodyweight, assisted as needed.',
          ),
          _branchOptionFromCategory(
            track: track,
            category: SkillCategoryCatalog.hinge,
            pathId: 'weighted',
            rationale:
                'The hinge slot with a gym: the Romanian deadlift ladder trains the posterior chain under load.',
          ),
        ];
    }
  }

  Map<TrainingTrack, TrainingBranchOption> resolveSelectedBranches(
    Map<TrainingTrack, String> branchSelections,
  ) {
    final resolved = <TrainingTrack, TrainingBranchOption>{};

    for (final track in TrainingTrack.values) {
      final options = branchOptionsForTrack(track);
      final savedId = branchSelections[track];
      final defaultId = _defaultBranchIds[track];

      resolved[track] = options.firstWhere(
        (option) => option.id == savedId,
        orElse: () => options.firstWhere(
          (option) => option.id == defaultId,
          orElse: () => options.first,
        ),
      );
    }

    return resolved;
  }

  Exercise? currentExerciseForOption(
    TrainingBranchOption option,
    Map<String, ExerciseStatus> progressMap,
  ) {
    return _pickCurrentExercise(
      _TrainingBranch(
        track: option.track,
        sourceCategory: option.sourceCategory,
        sourceSkillCategoryId: option.sourceSkillCategoryId,
        exerciseIds: option.exerciseIds,
      ),
      progressMap,
    );
  }

  List<TrainingRecommendationItem> _buildPushPullItems(
    TrainingSessionType sessionType,
    Map<String, ExerciseStatus> progressMap,
    Map<TrainingTrack, TrainingBranchOption> selectedBranches,
  ) {
    switch (sessionType) {
      case TrainingSessionType.pull:
        return _buildItems(_pullDayBranches(selectedBranches), progressMap);
      case TrainingSessionType.rest:
        return const [];
      case TrainingSessionType.push:
      default:
        return _buildItems(_pushDayBranches(selectedBranches), progressMap);
    }
  }

  List<TrainingRecommendationItem> _buildUpperLowerItems(
    TrainingSessionType sessionType,
    Map<String, ExerciseStatus> progressMap,
    Map<TrainingTrack, TrainingBranchOption> selectedBranches,
  ) {
    switch (sessionType) {
      case TrainingSessionType.lower:
        return _buildItems(_lowerDayBranches(selectedBranches), progressMap);
      case TrainingSessionType.rest:
        return const [];
      case TrainingSessionType.upper:
      default:
        return _buildItems(
          _upperDayBranches(progressMap, selectedBranches),
          progressMap,
        );
    }
  }

  List<TrainingRecommendationItem> _buildItems(
    List<_TrainingBranch> branches,
    Map<String, ExerciseStatus> progressMap,
  ) {
    final items = <TrainingRecommendationItem>[];

    for (final branch in branches) {
      final exercise = _pickCurrentExercise(branch, progressMap);
      if (exercise == null) continue;

      items.add(
        TrainingRecommendationItem(
          track: branch.track,
          exercise: exercise,
          status: progressMap[exercise.id] ?? ExerciseStatus.inactive,
          sourceCategory: branch.sourceCategory,
          sourceSkillCategoryId: branch.sourceSkillCategoryId.isEmpty
              ? branch.sourceCategory.id
              : branch.sourceSkillCategoryId,
          progressionExerciseIds: branch.exerciseIds,
        ),
      );
    }

    return items;
  }

  Exercise? _pickCurrentExercise(
    _TrainingBranch branch,
    Map<String, ExerciseStatus> progressMap,
  ) {
    final exercises = branch.exerciseIds
        .map(ExerciseCatalog.findById)
        .whereType<Exercise>()
        .toList();

    if (exercises.isEmpty) return null;

    for (final exercise in exercises) {
      if (progressMap[exercise.id] == ExerciseStatus.active) {
        return exercise;
      }
    }

    for (final exercise in exercises) {
      if (!(progressMap[exercise.id]?.isCleared ?? false)) {
        return exercise;
      }
    }

    return exercises.last;
  }

  List<_TrainingBranch> _upperDayBranches(
    Map<String, ExerciseStatus> progressMap,
    Map<TrainingTrack, TrainingBranchOption> selectedBranches,
  ) {
    final primaryPush = _preferCategory(
      primary: ExerciseCategory.verticalPush,
      secondary: ExerciseCategory.horizontalPush,
      progressMap: progressMap,
    );
    final primaryPull = _preferCategory(
      primary: ExerciseCategory.verticalPull,
      secondary: ExerciseCategory.horizontalPull,
      progressMap: progressMap,
    );

    final verticalPushBranch =
        _branchFromOption(selectedBranches[TrainingTrack.verticalPush]!);
    final horizontalPushBranch =
        _branchFromOption(selectedBranches[TrainingTrack.horizontalPush]!);
    final verticalPullBranch =
        _branchFromOption(selectedBranches[TrainingTrack.verticalPull]!);
    final horizontalPullBranch =
        _branchFromOption(selectedBranches[TrainingTrack.horizontalPull]!);

    final primaryPushBranch = primaryPush == ExerciseCategory.verticalPush
        ? verticalPushBranch
        : horizontalPushBranch;
    final secondaryPushBranch = primaryPush == ExerciseCategory.verticalPush
        ? horizontalPushBranch
        : verticalPushBranch;
    final primaryPullBranch = primaryPull == ExerciseCategory.verticalPull
        ? verticalPullBranch
        : horizontalPullBranch;
    final secondaryPullBranch = primaryPull == ExerciseCategory.verticalPull
        ? horizontalPullBranch
        : verticalPullBranch;

    return [
      _branchFromOption(selectedBranches[TrainingTrack.skillWork]!),
      primaryPushBranch,
      primaryPullBranch,
      secondaryPushBranch,
      secondaryPullBranch,
    ];
  }

  ExerciseCategory _preferCategory({
    required ExerciseCategory primary,
    required ExerciseCategory secondary,
    required Map<String, ExerciseStatus> progressMap,
  }) {
    final primaryScore = _categoryScore(primary, progressMap);
    final secondaryScore = _categoryScore(secondary, progressMap);

    if (secondaryScore > primaryScore) {
      return secondary;
    }

    return primary;
  }

  int _categoryScore(
    ExerciseCategory category,
    Map<String, ExerciseStatus> progressMap,
  ) {
    var score = 0;

    for (final exercise in ExerciseCatalog.forCategory(category)) {
      final status = progressMap[exercise.id];
      switch (status) {
        case ExerciseStatus.mastered:
          score += 2;
        case ExerciseStatus.active:
          score += 1;
        case ExerciseStatus.inactive:
        case null:
          break;
      }
    }

    return score;
  }

  List<_TrainingBranch> _fullBodyBranches(
    Map<TrainingTrack, TrainingBranchOption> selectedBranches,
  ) {
    return [
      _branchFromOption(selectedBranches[TrainingTrack.skillWork]!),
      _branchFromOption(selectedBranches[TrainingTrack.verticalPush]!),
      _branchFromOption(selectedBranches[TrainingTrack.horizontalPush]!),
      _branchFromOption(selectedBranches[TrainingTrack.verticalPull]!),
      _branchFromOption(selectedBranches[TrainingTrack.horizontalPull]!),
      _branchFromOption(selectedBranches[TrainingTrack.core]!),
      _branchFromOption(selectedBranches[TrainingTrack.squat]!),
      _branchFromOption(selectedBranches[TrainingTrack.hinge]!),
    ];
  }

  List<_TrainingBranch> _pushDayBranches(
    Map<TrainingTrack, TrainingBranchOption> selectedBranches,
  ) {
    return [
      _branchFromOption(selectedBranches[TrainingTrack.skillWork]!),
      _branchFromOption(selectedBranches[TrainingTrack.horizontalPush]!),
      _branchFromOption(selectedBranches[TrainingTrack.verticalPush]!),
      _branchFromOption(selectedBranches[TrainingTrack.squat]!),
      _branchFromOption(selectedBranches[TrainingTrack.core]!),
    ];
  }

  List<_TrainingBranch> _pullDayBranches(
    Map<TrainingTrack, TrainingBranchOption> selectedBranches,
  ) {
    return [
      _branchFromOption(selectedBranches[TrainingTrack.skillWork]!),
      _branchFromOption(selectedBranches[TrainingTrack.horizontalPull]!),
      _branchFromOption(selectedBranches[TrainingTrack.verticalPull]!),
      _branchFromOption(selectedBranches[TrainingTrack.hinge]!),
      _branchFromOption(selectedBranches[TrainingTrack.core]!),
    ];
  }

  List<_TrainingBranch> _lowerDayBranches(
    Map<TrainingTrack, TrainingBranchOption> selectedBranches,
  ) {
    return [
      _branchFromOption(selectedBranches[TrainingTrack.squat]!),
      _branchFromOption(selectedBranches[TrainingTrack.hinge]!),
      _branchFromOption(selectedBranches[TrainingTrack.core]!),
    ];
  }

  _TrainingBranch _branchFromOption(TrainingBranchOption option) {
    return _TrainingBranch(
      track: option.track,
      sourceCategory: option.sourceCategory,
      sourceSkillCategoryId: option.sourceSkillCategoryId,
      exerciseIds: option.exerciseIds,
    );
  }

  TrainingBranchOption _branchOptionFromCategory({
    required TrainingTrack track,
    required SkillCategory category,
    required String pathId,
    required String rationale,
  }) {
    // pathFor, not a raw map lookup: a track can sit on a declared branch
    // ('main') that has no path of its own and resolves to the shared trunk.
    final exercises = category.pathFor(pathId);

    return TrainingBranchOption(
      id: '${category.id}:$pathId',
      track: track,
      sourceCategory: category.track,
      sourceSkillCategoryId: category.id,
      trainingPathId: pathId,
      title: _branchTitle(category, pathId),
      subtitle: category.subtitle,
      rationale: rationale,
      exerciseIds: exercises,
    );
  }

  String _branchTitle(SkillCategory category, String pathId) {
    final label = _pathLabel(category, pathId);
    if (label.toLowerCase() == 'main') {
      return category.title;
    }
    // A slot category's title is the slot ('Hinge'), not a skill — its
    // branches are already named after the exercise they train.
    if (!category.isBrowsable) {
      return label;
    }
    return '$label ${category.title}';
  }

  String _pathLabel(SkillCategory category, String pathId) {
    for (final branch in category.branches) {
      if (branch.id == pathId) return branch.label;
    }

    return pathId
        .split('_')
        .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
        .join(' ');
  }
}

class _TrainingBranch {
  final TrainingTrack track;
  final ExerciseCategory sourceCategory;
  final String sourceSkillCategoryId;
  final List<String> exerciseIds;

  const _TrainingBranch({
    required this.track,
    required this.sourceCategory,
    this.sourceSkillCategoryId = '',
    required this.exerciseIds,
  });
}
