import 'dart:math' as math;

import '../catalog/exercise_catalog.dart';
import '../catalog/skill_category_catalog.dart';
import '../models/exercise_model.dart';
import '../models/exercise_progress_model.dart';
import '../models/progression_event_model.dart';
import '../models/training_program_model.dart';
import 'achievable_load.dart';
import 'exercise_log_service.dart';
import 'progress_service.dart';
import 'weight_unit_service.dart';
import 'progression_event_service.dart';
import 'skill_track_service.dart';
import 'training_program_service.dart';

/// One exercise's outcome in a saved workout session: the exercise as it was
/// logged (program section intact, so targets match what the user saw) and
/// the total volume achieved across all sets (reps, or seconds when timed).
class SessionExerciseResult {
  final Exercise exercise;
  final int volume;
  final List<SessionSetResult> sets;
  final bool wasManuallyAdded;

  /// True when the exercise is an accessory rather than a step of a skill
  /// tree: nothing is mastered and nothing is activated, and the only thing
  /// a session can move is its own reps and weight.
  final bool isAccessory;

  /// Progression track the exercise was trained under (TrainingTrack
  /// dbValue); recorded on the events this result produces.
  final String? trackId;

  const SessionExerciseResult({
    required this.exercise,
    required this.volume,
    this.sets = const [],
    this.wasManuallyAdded = false,
    this.isAccessory = false,
    this.trackId,
  });
}

/// One completed set, retained for rules that must be met set-by-set rather
/// than by total volume (manual skill-tree fast-forwarding in particular).
class SessionSetResult {
  final int value;
  final double weightKg;

  const SessionSetResult({required this.value, this.weightKg = 0});
}

/// A resolved sets × value target (reps, or seconds when timed).
class ExerciseTarget {
  final int sets;
  final int value;

  /// Working weight the target is to be performed at, where the exercise
  /// carries one. Null leaves whatever weight is already stored alone.
  final double? weightKg;

  /// True when the ladder moved the weight — a managed accessory topped its
  /// rep window and stepped up a load. False when [weightKg] merely records
  /// what the user lifted, which is a baseline, not a level-up.
  final bool weightStepped;

  const ExerciseTarget({
    required this.sets,
    required this.value,
    this.weightKg,
    this.weightStepped = false,
  });

  /// Total volume the target requires. Reaching a target is evaluated on
  /// total volume: 18 total reps satisfies 3 × 6 regardless of how the reps
  /// were distributed across sets.
  int get volume => sets * value;
}

/// The progression changes one saved session earns: status transitions
/// (mastered / newly activated), incremental target increases, branch
/// selections implied by fork resolution, and forks the user must decide.
/// A tree that hands its slot to another one when a given step masters:
/// today the dips foundation ending in the handstand push-up tree. The
/// hand-off is decided outside the ladder rules — from the user's answers
/// — and applied here, so the outcome carries it like any other change.
class TreeHandoff {
  final String fromCategoryId;

  /// The step whose mastery hands the slot over.
  final String atExerciseId;
  final String toCategoryId;
  final String toBranchId;

  const TreeHandoff({
    required this.fromCategoryId,
    required this.atExerciseId,
    required this.toCategoryId,
    required this.toBranchId,
  });

  /// The dips → handstand push-up hand-off at the last shared dip. It is
  /// the default; only a strength archetype with a way to add load stays
  /// in dips on the weighted branch, and a program already running the
  /// handstand tree has nothing to hand over.
  static const TreeHandoff dipsToHandstand = TreeHandoff(
    fromCategoryId: SkillCategoryCatalog.dipsId,
    atExerciseId: 'dips_parallel_bar_dips',
    toCategoryId: SkillCategoryCatalog.handstandPushupsId,
    toBranchId: 'main',
  );

  static List<TreeHandoff> rulesFor({
    required bool prefersStrength,
    required bool canAddWeight,
    required Set<String> includedCategoryIds,
  }) {
    return [
      if (!(prefersStrength && canAddWeight) &&
          !includedCategoryIds.contains(dipsToHandstand.toCategoryId))
        dipsToHandstand,
    ];
  }
}

class SessionProgressionOutcome {
  final Map<String, ExerciseStatus> statusChanges;
  final Map<String, ExerciseTarget> targetChanges;

  /// mastered exercise id → the exercise its mastery activated.
  final Map<String, String> activationsByMastered;

  /// A manually logged exercise can move the active node without mastering
  /// the old one. This maps the node being left to the newly active node.
  final Map<String, String> shortcutActivationsBySource;

  /// Statuses before an out-of-band change — a manual shortcut, or the
  /// backfill that masters a jumped-over step when its destination masters —
  /// used to write reversible ledger events.
  final Map<String, ExerciseStatus> previousStatuses;

  /// Branches chosen by goal-driven fork resolution (skill category id →
  /// branch id), to be saved so future workouts follow the new branch.
  final Map<String, String> branchesToPersist;

  /// Exercises mastered at a fork that neither the user's selections, goals,
  /// nor defaults decide — the user must pick the branch themselves.
  final List<String> branchChoicesNeeded;

  /// Slots that moved to another tree this session: the old track pauses,
  /// the new one starts. The activation itself is in
  /// [activationsByMastered], keyed by the step that handed over.
  final List<TreeHandoff> treeHandoffs;

  const SessionProgressionOutcome({
    required this.statusChanges,
    required this.targetChanges,
    this.activationsByMastered = const {},
    this.shortcutActivationsBySource = const {},
    this.previousStatuses = const {},
    this.branchesToPersist = const {},
    this.branchChoicesNeeded = const [],
    this.treeHandoffs = const [],
  });

  bool get isEmpty =>
      statusChanges.isEmpty &&
      targetChanges.isEmpty &&
      branchChoicesNeeded.isEmpty;
}

/// Advances skill-path progress after a workout is saved.
///
/// Each progression exercise carries an incremental target that climbs from
/// an initial 3 × 6 (3 × 10s timed) toward the live global mastery target:
/// reaching the current target raises it by one increment for the next
/// workout, and reaching the mastery target — checked first, so overshooting
/// masters early — marks the exercise mastered and activates the next move in
/// its skill path. Failing a target changes nothing.
///
/// The mastery target is read from [MasteryTargetSettings] at evaluation
/// time, never snapshotted, so changing the global setting applies to active
/// and future exercises but never removes mastery or resets stored targets.
class ExerciseProgressionService {
  final _progressService = ProgressService();
  final _eventService = ProgressionEventService();
  final _skillTrackService = SkillTrackService();
  final _logService = ExerciseLogService();

  /// Ladder start: 3 × 6 reps, or 3 × 10s for timed exercises.
  static const int initialTargetSets = 3;
  static const int initialTargetReps = 6;
  static const int initialTargetSeconds = 10;

  /// Per-set increase when the current target is reached.
  static const int targetIncrementReps = 1;
  static const int targetIncrementSeconds = 5;

  /// Timed detection reads the explicit catalog flag. The old name heuristic
  /// ("hold"/"hang"/"lever"…) both missed isometrics like L-sits and wrongly
  /// timed rep movements like handstand push-ups and hanging leg raises.
  static bool isTimedExercise(Exercise exercise) => exercise.isTimed;

  /// Initial per-set ladder value for an exercise that was never advanced.
  static int initialTargetValueForExercise(Exercise exercise) {
    return isTimedExercise(exercise) ? initialTargetSeconds : initialTargetReps;
  }

  /// Per-set increase applied when the current target is reached.
  static int targetIncrementForExercise(Exercise exercise) {
    return isTimedExercise(exercise)
        ? targetIncrementSeconds
        : targetIncrementReps;
  }

  /// Per-set value the exercise must reach (as total volume) to be mastered,
  /// from the live global settings.
  static int masteryValueForExercise(
    Exercise exercise,
    MasteryTargetSettings settings,
  ) {
    return isTimedExercise(exercise)
        ? settings.secondsPerSet
        : settings.repsPerSet;
  }

  /// The user's current incremental target for a progression exercise:
  /// stored state when present, the initial ladder target otherwise. The
  /// value is clamped to the live mastery target so users are never shown a
  /// goal harder than mastery requires; the stored value stays untouched, so
  /// raising the setting back restores it.
  static ExerciseTarget currentTargetForExercise(
    Exercise exercise, {
    ExerciseProgress? progress,
    MasteryTargetSettings masterySettings = MasteryTargetSettings.defaults,
  }) {
    final storedValue =
        progress?.currentTargetValue ?? initialTargetValueForExercise(exercise);

    return ExerciseTarget(
      sets: progress?.currentTargetSets ?? initialTargetSets,
      value: math.min(
        storedValue,
        masteryValueForExercise(exercise, masterySettings),
      ),
    );
  }

  /// The target that masters the exercise, at the user's current set count.
  static ExerciseTarget masteryTargetForExercise(
    Exercise exercise, {
    ExerciseProgress? progress,
    MasteryTargetSettings masterySettings = MasteryTargetSettings.defaults,
  }) {
    return ExerciseTarget(
      sets: progress?.currentTargetSets ?? initialTargetSets,
      value: masteryValueForExercise(exercise, masterySettings),
    );
  }

  /// The working weight to show next to a target, or null for the bodyweight
  /// exercises that make up almost everything. Only the loaded lifts (barbell
  /// squat, Romanian deadlift) carry one, set when the program is built.
  static String? weightLabelFor(ExerciseProgress? progress) {
    final weightKg = progress?.currentTargetWeightKg;
    if (weightKg == null || weightKg <= 0) return null;
    return '${WeightUnitService.displayText(weightKg)} '
        '${WeightUnitService.unit.suffix}';
  }

  /// Per-set target for accessory (non-progression) exercises, derived from
  /// the catalog. Progression exercises use [currentTargetForExercise].
  ///
  /// A reps × weight accessory opens at the floor of the auto-progression
  /// window whether or not it is being managed: 3 × 6 is the prescription,
  /// and the switch decides only whether it moves from there.
  static int targetValueForExercise(Exercise exercise) {
    if (supportsAutoProgression(exercise)) return accessoryRepFloor;
    if (isTimedExercise(exercise)) {
      if (exercise.difficulty <= 1) return 30;
      if (exercise.difficulty <= 3) return 20;
      return 12;
    }

    if (exercise.difficulty <= 1) return 12;
    if (exercise.difficulty <= 3) return 8;
    return 5;
  }

  /// Where a managed accessory's reps start — the same 3 × 6 a skill-tree
  /// step opens on. The top of the window is the live global mastery target,
  /// exactly as it is for the tree: reach it and the weight takes a step and
  /// the reps start again here.
  static const int accessoryRepFloor = initialTargetReps;

  /// Whether Forma can manage this movement's reps and weight for the user.
  /// Only accessories measured in reps × weight: a movement counted in reps
  /// alone has no weight to step, a hold is not counted in reps, and a
  /// skill-tree step already climbs a ladder of its own.
  static bool supportsAutoProgression(Exercise exercise) =>
      exercise.isLibrary && exercise.isWeighted && !exercise.isTimed;

  /// Whether Forma is managing this accessory right now. Absent state reads
  /// as on: auto progression is the default, and the flag is only stored
  /// once the user turns it off.
  static bool autoProgressionEnabled(
    Exercise exercise, {
    ExerciseProgress? progress,
  }) =>
      supportsAutoProgression(exercise) && (progress?.autoProgression ?? true);

  /// Where the accessories a program adds on its own open, per exercise:
  /// a metric gym and an imperial gym start on different plates, so each
  /// carries both rather than one converted into the other. A dumbbell
  /// weight is per hand; a cable weight is the whole stack.
  static const Map<String, ({double kg, double lb})> _accessoryOpeningWeights =
      {
    'lateral_raise_dumbbell': (kg: 2.5, lb: 5),
    'bicep_curl_dumbbell': (kg: 5, lb: 10),
    // No longer added by the program; kept for the days that still hold it.
    'face_pull': (kg: 10, lb: 20),
    // Bodyweight to begin with; the user adds load when it stops being work.
    'standing_calf_raise': (kg: 0, lb: 0),
  };

  /// The weight an accessory opens on when the program added it and nothing
  /// has been lifted yet, in stored kilograms — or null for one that has no
  /// stated start and waits for the user's first weight.
  static double? accessoryOpeningWeightKg(Exercise exercise) {
    final opening = _accessoryOpeningWeights[exercise.id];
    if (opening == null) return null;
    return WeightUnitService.unit == WeightUnit.lb
        ? opening.lb * WeightUnitService.kgPerLb
        : opening.kg;
  }

  /// What an accessory prescribes: where auto progression has got to when it
  /// has moved at all, the catalog formula otherwise. The weight is the
  /// working weight to lift: what was last set, else the exercise's stated
  /// opening weight, else null until something sets one.
  static ExerciseTarget accessoryTargetFor(
    Exercise exercise, {
    ExerciseProgress? progress,
  }) {
    return ExerciseTarget(
      sets: progress?.currentTargetSets ?? setCountForExercise(exercise),
      value: progress?.currentTargetValue ?? targetValueForExercise(exercise),
      weightKg:
          progress?.currentTargetWeightKg ?? accessoryOpeningWeightKg(exercise),
    );
  }

  /// The load an accessory should ask for next: the equipment's next rung
  /// above the weight it is at, not a fixed number of kilograms — a dumbbell
  /// rack and a barbell do not climb the same way.
  static double nextAccessoryWeightKg(Exercise exercise, double fromKg) =>
      AchievableLoad.nextKg(fromKg, exercise.loadType);

  /// Prescribed set count for accessory (non-progression) exercises.
  static int setCountForExercise(Exercise exercise) {
    return switch (exercise.programSection) {
      ExerciseProgramSection.warmup => 2,
      ExerciseProgramSection.skillWork => 3,
      ExerciseProgramSection.mainExercises => exercise.difficulty >= 4 ? 4 : 3,
      ExerciseProgramSection.coolDown => 2,
    };
  }

  /// Pure progression rule, separated from persistence so it is testable.
  ///
  /// For each result (mastered exercises are left out, so a session can never
  /// be applied to them again):
  /// 1. Mastery first: volume ≥ sets × mastery value masters the exercise —
  ///    overshooting the current target masters early — and activates the
  ///    next move in its skill path (fork resolution below). Mastery also
  ///    masters every step still uncleared earlier on the exercise's path:
  ///    a manual jump leaves the steps it cleared past locked, and mastering
  ///    the jumped-to exercise is what proves them.
  /// 2. Otherwise, volume ≥ the current target's volume raises the target by
  ///    one increment, capped at the mastery value.
  /// 3. Otherwise nothing changes: the target holds and no progress is lost.
  ///
  /// At a fork — the mastered exercise has different successors on different
  /// branches — the next move is decided in order by:
  /// 1. the track's active branch ([activeBranchByCategory]),
  /// 2. the branch a goal skill points at ([goalSkillIds]) — which is then
  ///    returned in [SessionProgressionOutcome.branchesToPersist]; goals
  ///    pointing at different branches never auto-pick,
  /// 3. the category's default branch,
  /// 4. otherwise the fork is reported in `branchChoicesNeeded` for the user
  ///    to decide.
  static SessionProgressionOutcome computeSessionOutcome({
    required List<SessionExerciseResult> results,
    required Map<String, ExerciseProgress> progressRows,
    MasteryTargetSettings masterySettings = MasteryTargetSettings.defaults,
    Map<String, String> activeBranchByCategory = const {},
    List<String> goalSkillIds = const [],
    double? bodyweightKg,
    List<TreeHandoff> handoffs = const [],
  }) {
    final statusChanges = <String, ExerciseStatus>{};
    final targetChanges = <String, ExerciseTarget>{};
    final activationsByMastered = <String, String>{};
    final shortcutActivationsBySource = <String, String>{};
    final previousStatuses = <String, ExerciseStatus>{};
    final branchesToPersist = <String, String>{};
    final branchChoicesNeeded = <String>[];
    final treeHandoffs = <TreeHandoff>[];

    ExerciseStatus statusOf(String id) =>
        statusChanges[id] ??
        progressRows[id]?.status ??
        ExerciseStatus.inactive;

    for (final result in results) {
      final exercise = result.exercise;

      // An accessory is not on any path: it is never mastered, activates
      // nothing, and moves only its own reps and weight.
      if (result.isAccessory) {
        final change = accessoryTargetChange(
          result: result,
          progress: progressRows[exercise.id],
          masterySettings: masterySettings,
        );
        if (change != null) targetChanges[exercise.id] = change;
        continue;
      }

      if (statusOf(exercise.id) == ExerciseStatus.mastered) continue;

      if (result.wasManuallyAdded &&
          _applyManualShortcut(
            result: result,
            progressRows: progressRows,
            statusChanges: statusChanges,
            shortcutActivationsBySource: shortcutActivationsBySource,
            previousStatuses: previousStatuses,
            branchesToPersist: branchesToPersist,
            activeBranchByCategory: activeBranchByCategory,
            masterySettings: masterySettings,
            bodyweightKg: bodyweightKg,
          )) {
        continue;
      }

      // A manually added inactive node only changes progression when it
      // qualifies for the explicit shortcut above. Manually adding the
      // already-active node still uses the ordinary ladder rules below.
      if (result.wasManuallyAdded &&
          statusOf(exercise.id) == ExerciseStatus.inactive) {
        continue;
      }

      final current = currentTargetForExercise(
        exercise,
        progress: progressRows[exercise.id],
        masterySettings: masterySettings,
      );
      final masteryValue = masteryValueForExercise(exercise, masterySettings);
      final masteryVolume = current.sets * masteryValue;

      // Performing this exercise at the ladder's starting volume (3 × 6
      // reps, 3 × 10s timed) proves every step below it: the debt a manual
      // jump left locked settles the first time the jumped-to exercise is
      // actually performed, not only when it masters. On an ordinary path
      // everything earlier is already cleared, so nothing changes.
      if (result.volume >=
          initialTargetSets * initialTargetValueForExercise(exercise)) {
        for (final id in _unclearedPredecessors(
          exercise,
          statusOf: statusOf,
          activeBranchByCategory: activeBranchByCategory,
        )) {
          previousStatuses.putIfAbsent(id, () => statusOf(id));
          statusChanges[id] = ExerciseStatus.mastered;
        }
      }

      if (result.volume >= masteryVolume) {
        statusChanges[exercise.id] = ExerciseStatus.mastered;

        // A hand-off beats the tree's own successor: the slot moves to the
        // other tree, whose first unmastered step becomes the thing to
        // train. Nothing in this tree activates.
        final handoff = _handoffAt(exercise.id, handoffs);
        if (handoff != null) {
          final path = SkillCategoryCatalog.findById(handoff.toCategoryId)
                  ?.pathFor(handoff.toBranchId) ??
              const [];
          String? nextId;
          for (final id in path) {
            if (statusOf(id) != ExerciseStatus.mastered) {
              nextId = id;
              break;
            }
          }
          if (nextId != null) {
            if (statusOf(nextId) == ExerciseStatus.inactive) {
              statusChanges[nextId] = ExerciseStatus.active;
            }
            activationsByMastered[exercise.id] = nextId;
            treeHandoffs.add(handoff);
            continue;
          }
        }

        // The load this mastery proved. A rung further up that resolves to
        // the same weight — 25% of a light user's bodyweight is the empty
        // bar, and so was the rung before it — asks for nothing new, so it
        // is proved too, and the next thing to train is the first rung that
        // is actually heavier.
        var mastered = exercise;
        var provenLoadKg = requiredExternalWeightKg(exercise, bodyweightKg);
        while (true) {
          final resolution = _resolveSuccessor(
            mastered,
            activeBranchByCategory: activeBranchByCategory,
            goalSkillIds: goalSkillIds,
          );
          if (resolution.choiceNeeded) {
            branchChoicesNeeded.add(mastered.id);
            break;
          }
          final nextId = resolution.nextExerciseId;
          if (nextId == null || statusOf(nextId) == ExerciseStatus.mastered) {
            break;
          }
          if (resolution.persistCategoryId != null &&
              resolution.persistBranchId != null) {
            branchesToPersist[resolution.persistCategoryId!] =
                resolution.persistBranchId!;
          }

          final next = ExerciseCatalog.findById(nextId);
          final nextLoadKg = next == null
              ? null
              : requiredExternalWeightKg(next, bodyweightKg);
          final sameLoad = next != null &&
              next.isWeighted &&
              next.weightFormula != null &&
              provenLoadKg != null &&
              provenLoadKg > 0 &&
              nextLoadKg != null &&
              nextLoadKg <= provenLoadKg + 1e-9;

          if (!sameLoad) {
            if (statusOf(nextId) == ExerciseStatus.inactive) {
              statusChanges[nextId] = ExerciseStatus.active;
              activationsByMastered[mastered.id] = nextId;
            }
            break;
          }

          // Proved, not activated: it was never the thing to train, so the
          // feed shows it cleared and rollback returns it to where it was.
          previousStatuses.putIfAbsent(nextId, () => statusOf(nextId));
          statusChanges[nextId] = ExerciseStatus.mastered;
          mastered = next;
        }
      } else if (result.volume >= current.volume) {
        targetChanges[exercise.id] = ExerciseTarget(
          sets: current.sets,
          value: math.min(
            current.value + targetIncrementForExercise(exercise),
            masteryValue,
          ),
        );
      }
    }

    return SessionProgressionOutcome(
      statusChanges: statusChanges,
      targetChanges: targetChanges,
      activationsByMastered: activationsByMastered,
      shortcutActivationsBySource: shortcutActivationsBySource,
      previousStatuses: previousStatuses,
      branchesToPersist: branchesToPersist,
      branchChoicesNeeded: branchChoicesNeeded,
      treeHandoffs: treeHandoffs,
    );
  }

  static TreeHandoff? _handoffAt(String exerciseId, List<TreeHandoff> rules) {
    for (final rule in rules) {
      if (rule.atExerciseId == exerciseId) return rule;
    }
    return null;
  }

  /// What one session moves for an accessory Forma is managing, or null when
  /// nothing about it changes.
  ///
  /// Two things happen here, and the first happens whether or not the session
  /// went well:
  ///
  /// 1. **The weight the user actually lifted becomes the baseline.** Editing
  ///    an accessory's weight mid-session is how people say what it should be
  ///    — so it is taken as said, rather than read as a reason to stop
  ///    managing the exercise.
  /// 2. **Reaching the target moves it**, the way a skill-tree step moves:
  ///    reaching the ceiling — the global mastery target, 3 × 8 by default —
  ///    is checked first, from wherever the goal is, and takes the next load
  ///    the equipment can make with the reps back at 3 × 6. Short of that,
  ///    reaching the current goal adds one rep. Falling short changes nothing
  ///    but the baseline.
  ///
  /// Returns null when auto progression is off, when the movement cannot have
  /// it, and when the session leaves both reps and weight where they were.
  static ExerciseTarget? accessoryTargetChange({
    required SessionExerciseResult result,
    ExerciseProgress? progress,
    MasteryTargetSettings masterySettings = MasteryTargetSettings.defaults,
  }) {
    final exercise = result.exercise;
    if (!autoProgressionEnabled(exercise, progress: progress)) return null;

    final current = accessoryTargetFor(exercise, progress: progress);
    final ceiling = masterySettings.repsPerSet;
    final lifted = result.sets.fold<double>(
      0,
      (heaviest, set) => set.weightKg > heaviest ? set.weightKg : heaviest,
    );
    final baseline = lifted > 0 ? lifted : (current.weightKg ?? 0);
    final movedBaseline = baseline != (current.weightKg ?? 0);

    // The ceiling first, so a session that overshoots the goal is not held
    // to climbing one rep at a time.
    if (result.volume >= current.sets * ceiling) {
      return ExerciseTarget(
        sets: current.sets,
        value: accessoryRepFloor,
        weightKg: nextAccessoryWeightKg(exercise, baseline),
        weightStepped: true,
      );
    }

    if (result.volume < current.volume) {
      // The target held. Only a hand-set weight is worth writing.
      return movedBaseline
          ? ExerciseTarget(
              sets: current.sets,
              value: current.value,
              weightKg: baseline,
            )
          : null;
    }

    return ExerciseTarget(
      sets: current.sets,
      value: math.min(
        current.value + targetIncrementForExercise(exercise),
        ceiling,
      ),
      weightKg: movedBaseline ? baseline : null,
    );
  }

  /// Added load required by a weighted skill rung: the catalog's formula —
  /// `user_bodyweight * factor` (or bare `user_bodyweight`) is the external
  /// load itself, and a `0…` setting means the movement is done unloaded —
  /// snapped to what the rung's equipment can actually make. A quarter of
  /// 74 kg is 18.6 kg, and the answer is the 20 kg bar; a quarter of 86 kg is
  /// 21.5 kg, and the answer is 22.5 kg.
  static double? requiredExternalWeightKg(
    Exercise exercise,
    double? bodyweightKg,
  ) {
    if (!exercise.isWeighted) return 0;
    final formula = exercise.weightFormula?.replaceAll(' ', '');
    if (formula == null) return null;
    if (formula.startsWith('0')) return 0;

    final match = RegExp(
      r'^user_bodyweight(?:\*([0-9]+(?:\.[0-9]+)?))?$',
    ).firstMatch(formula);
    if (match == null) return null;
    final factor = match.group(1);
    if (bodyweightKg == null || bodyweightKg <= 0) return null;
    return AchievableLoad.snapKg(
      bodyweightKg * (factor == null ? 1 : double.parse(factor)),
      exercise.loadType,
    );
  }

  static bool _meetsManualShortcutMinimum(
    SessionExerciseResult result,
    double? bodyweightKg,
  ) {
    final minimumValue =
        result.exercise.isTimed ? initialTargetSeconds : initialTargetReps;
    final requiredWeight = requiredExternalWeightKg(
      result.exercise,
      bodyweightKg,
    );
    if (result.exercise.isWeighted && requiredWeight == null) return false;

    return result.sets
            .where(
              (set) =>
                  set.value >= minimumValue &&
                  (!result.exercise.isWeighted ||
                      set.weightKg + 0.001 >= requiredWeight!),
            )
            .length >=
        initialTargetSets;
  }

  static bool _applyManualShortcut({
    required SessionExerciseResult result,
    required Map<String, ExerciseProgress> progressRows,
    required Map<String, ExerciseStatus> statusChanges,
    required Map<String, String> shortcutActivationsBySource,
    required Map<String, ExerciseStatus> previousStatuses,
    required Map<String, String> branchesToPersist,
    required Map<String, String> activeBranchByCategory,
    required MasteryTargetSettings masterySettings,
    required double? bodyweightKg,
  }) {
    final destination = result.exercise;
    if (destination.skillCategoryId.isEmpty ||
        !_meetsManualShortcutMinimum(result, bodyweightKg)) {
      return false;
    }
    final category = SkillCategoryCatalog.findById(destination.skillCategoryId);
    if (category == null || category.trainingPaths.isEmpty) return false;

    ExerciseStatus originalStatus(String id) =>
        progressRows[id]?.status ?? ExerciseStatus.inactive;
    ExerciseStatus currentStatus(String id) =>
        statusChanges[id] ?? originalStatus(id);

    final selectedPathId =
        activeBranchByCategory[category.id] ?? category.defaultTrainingPathId;
    final selectedPath = category.pathFor(selectedPathId);
    String? activeId;
    for (final id in selectedPath) {
      if (currentStatus(id) == ExerciseStatus.active) {
        activeId = id;
        break;
      }
    }
    if (activeId == null) {
      for (final path in category.trainingPaths.values) {
        for (final id in path) {
          if (currentStatus(id) == ExerciseStatus.active) {
            activeId = id;
            break;
          }
        }
        if (activeId != null) break;
      }
    }
    if (activeId == null || activeId == destination.id) return false;
    if (currentStatus(destination.id) != ExerciseStatus.inactive) return false;

    String? destinationPathId;
    final declaredPath = category.trainingPaths[destination.branchId];
    if (declaredPath?.contains(destination.id) ?? false) {
      destinationPathId = destination.branchId;
    } else if (selectedPath.contains(destination.id)) {
      destinationPathId = selectedPathId;
    } else {
      for (final entry in category.trainingPaths.entries) {
        if (entry.value.contains(destination.id)) {
          destinationPathId = entry.key;
          break;
        }
      }
    }
    if (destinationPathId == null) return false;
    final destinationPath = category.pathFor(destinationPathId);
    final destinationIndex = destinationPath.indexOf(destination.id);
    final activeOnDestinationIndex = destinationPath.indexOf(activeId);

    var switchedFromFoundation = false;
    if (activeOnDestinationIndex >= 0 &&
        destinationIndex > activeOnDestinationIndex) {
      if (destinationPathId != selectedPathId) {
        final commonLength = _commonPrefixLength(selectedPath, destinationPath);
        switchedFromFoundation = activeOnDestinationIndex < commonLength;
      }
    } else {
      // Different post-foundation branch: the jump is only valid forward of
      // the shared foundation on both sides.
      final commonLength = _commonPrefixLength(selectedPath, destinationPath);
      if (!selectedPath.contains(activeId) ||
          selectedPath.indexOf(activeId) < commonLength ||
          destinationIndex < commonLength) {
        return false;
      }
    }

    void changeStatus(String id, ExerciseStatus status) {
      final before = currentStatus(id);
      if (before == status) return;
      previousStatuses.putIfAbsent(id, () => before);
      statusChanges[id] = status;
    }

    // One tree trains one exercise: the step being left stops being active.
    changeStatus(activeId, ExerciseStatus.inactive);

    // The jump only registers with three sets at the ladder's starting
    // value, and that performance already proves the whole route to the
    // destination: everything still uncleared earlier on its path masters
    // right away rather than waiting for the destination itself to master.
    for (final id in destinationPath.sublist(0, destinationIndex)) {
      if (!currentStatus(id).isCleared) {
        changeStatus(id, ExerciseStatus.mastered);
      }
    }

    final mastery = masteryTargetForExercise(
      destination,
      progress: progressRows[destination.id],
      masterySettings: masterySettings,
    );
    final mastered = result.volume >= mastery.volume;
    if (mastered) {
      changeStatus(destination.id, ExerciseStatus.mastered);
      if (destinationIndex + 1 < destinationPath.length) {
        final successorId = destinationPath[destinationIndex + 1];
        if (currentStatus(successorId) == ExerciseStatus.inactive) {
          changeStatus(successorId, ExerciseStatus.active);
          shortcutActivationsBySource[destination.id] = successorId;
        }
      }
    } else {
      changeStatus(destination.id, ExerciseStatus.active);
      shortcutActivationsBySource[activeId] = destination.id;
    }

    if (switchedFromFoundation) {
      branchesToPersist[category.id] = destinationPathId;
    }
    return true;
  }

  /// Steps earlier on [exercise]'s path that are not yet cleared — the debt a
  /// manual jump leaves behind, settled once the jumped-to exercise is
  /// performed at the ladder's starting volume.
  ///
  /// The path is resolved the way the manual shortcut resolves a destination:
  /// the exercise's own branch when it declares one that contains it, the
  /// track's active branch otherwise, any path containing it as a last
  /// resort. Sibling branches are never touched — only the route to the
  /// exercise itself.
  static List<String> _unclearedPredecessors(
    Exercise exercise, {
    required ExerciseStatus Function(String id) statusOf,
    required Map<String, String> activeBranchByCategory,
  }) {
    if (exercise.skillCategoryId.isEmpty) return const [];
    final category = SkillCategoryCatalog.findById(exercise.skillCategoryId);
    if (category == null) return const [];

    List<String>? path;
    final declared = category.trainingPaths[exercise.branchId];
    if (declared?.contains(exercise.id) ?? false) {
      path = declared;
    } else {
      final selectedId =
          activeBranchByCategory[category.id] ?? category.defaultTrainingPathId;
      final selected = category.pathFor(selectedId);
      if (selected.contains(exercise.id)) {
        path = selected;
      } else {
        for (final candidate in category.trainingPaths.values) {
          if (candidate.contains(exercise.id)) {
            path = candidate;
            break;
          }
        }
      }
    }
    if (path == null) return const [];

    return [
      for (final id in path.sublist(0, path.indexOf(exercise.id)))
        if (!statusOf(id).isCleared) id,
    ];
  }

  static int _commonPrefixLength(List<String> a, List<String> b) {
    var length = 0;
    while (length < a.length && length < b.length && a[length] == b[length]) {
      length++;
    }
    return length;
  }

  /// The move that follows [exercise], honoring the fork-resolution order in
  /// [computeSessionOutcome]. Candidates come from every training path in
  /// the catalog, so single-path categories (muscle-up, planche) resolve
  /// like any other.
  static _SuccessorResolution _resolveSuccessor(
    Exercise exercise, {
    required Map<String, String> activeBranchByCategory,
    required List<String> goalSkillIds,
  }) {
    final candidates = <({String categoryId, String pathId, String nextId})>[];
    for (final category in SkillCategoryCatalog.all()) {
      for (final entry in category.trainingPaths.entries) {
        final index = entry.value.indexOf(exercise.id);
        if (index >= 0 && index + 1 < entry.value.length) {
          candidates.add((
            categoryId: category.id,
            pathId: entry.key,
            nextId: entry.value[index + 1],
          ));
        }
      }
    }

    if (candidates.isEmpty) {
      return const _SuccessorResolution.none();
    }

    final distinctNexts = {for (final c in candidates) c.nextId};
    if (distinctNexts.length == 1) {
      return _SuccessorResolution(nextExerciseId: distinctNexts.first);
    }

    // 1. The track's active branch continues.
    final activeNexts = {
      for (final c in candidates)
        if (activeBranchByCategory[c.categoryId] == c.pathId) c.nextId,
    };
    if (activeNexts.length == 1) {
      return _SuccessorResolution(nextExerciseId: activeNexts.first);
    }
    if (activeNexts.length > 1) {
      return const _SuccessorResolution.choice();
    }

    // 2. A branch the user's goals point at — persisted so future workouts
    //    follow it. Conflicting goals never auto-pick.
    final goalBranchIds = {
      for (final goalId in goalSkillIds)
        if (TrainingProgramService.goalBranchIds[goalId] case final id?) id,
    };
    final goalCandidates = [
      for (final c in candidates)
        if (goalBranchIds.contains('${c.categoryId}:${c.pathId}')) c,
    ];
    final goalNexts = {for (final c in goalCandidates) c.nextId};
    if (goalNexts.length == 1) {
      final chosen = goalCandidates.first;
      return _SuccessorResolution(
        nextExerciseId: chosen.nextId,
        persistCategoryId: chosen.categoryId,
        persistBranchId: chosen.pathId,
      );
    }
    if (goalNexts.length > 1) {
      return const _SuccessorResolution.choice();
    }

    // 3. The category's default branch.
    final defaultNexts = {
      for (final c in candidates)
        if (SkillCategoryCatalog.findById(c.categoryId)
                ?.defaultTrainingPathId ==
            c.pathId)
          c.nextId,
    };
    if (defaultNexts.length == 1) {
      return _SuccessorResolution(nextExerciseId: defaultNexts.first);
    }

    // 4. Nothing decides the fork — the user does.
    return const _SuccessorResolution.choice();
  }

  /// Applies [computeSessionOutcome], persists every change for [userId],
  /// and records the changes as progression events tied to [sessionId].
  /// Returns the outcome so callers can update their in-memory state.
  ///
  /// Idempotent per session: when events for [sessionId] already exist the
  /// result was applied before, so nothing is evaluated or written again.
  Future<SessionProgressionOutcome> applySessionResults({
    required String userId,
    required String sessionId,
    required List<SessionExerciseResult> results,
    required Map<String, ExerciseProgress> progressRows,
    MasteryTargetSettings masterySettings = MasteryTargetSettings.defaults,
    Map<String, String> activeBranchByCategory = const {},
    List<String> goalSkillIds = const [],
    double? bodyweightKg,
    List<TreeHandoff> handoffs = const [],
  }) async {
    if (await _eventService.hasEventsForSession(userId, sessionId)) {
      return const SessionProgressionOutcome(
        statusChanges: {},
        targetChanges: {},
      );
    }

    final outcome = computeSessionOutcome(
      results: results,
      progressRows: progressRows,
      masterySettings: masterySettings,
      activeBranchByCategory: activeBranchByCategory,
      goalSkillIds: goalSkillIds,
      bodyweightKg: bodyweightKg,
      handoffs: handoffs,
    );
    for (final entry in outcome.statusChanges.entries) {
      await _progressService.upsert(userId, entry.key, entry.value);
    }
    for (final entry in outcome.targetChanges.entries) {
      await _progressService.upsertTarget(
        userId,
        entry.key,
        targetSets: entry.value.sets,
        targetValue: entry.value.value,
        // Only an accessory's target carries a weight; a null one leaves any
        // stored working weight alone.
        targetWeightKg: entry.value.weightKg,
      );
    }
    for (final entry in outcome.branchesToPersist.entries) {
      try {
        // A goal decided the fork: the skill track follows the goal's
        // branch from now on (created if the category wasn't tracked yet).
        await _skillTrackService.upsertTrack(
          userId,
          skillCategoryId: entry.key,
          branchId: entry.value,
        );
      } catch (_) {
        // Non-fatal: the successor is already active, so the program shows
        // the right exercise; only the stored branch preference lags.
      }
    }
    for (final handoff in outcome.treeHandoffs) {
      try {
        // The slot moved: the old tree pauses — its branch and progress
        // stay, so the Program tab can resume it — and the new tree starts.
        await _skillTrackService.setIncluded(
          userId,
          handoff.fromCategoryId,
          included: false,
        );
        await _skillTrackService.upsertTrack(
          userId,
          skillCategoryId: handoff.toCategoryId,
          branchId: handoff.toBranchId,
        );
      } catch (_) {
        // Non-fatal: the new tree's first step is already active, so the
        // next workout trains it; only the track rows lag.
      }
    }
    await _eventService.insertAll(
      userId,
      sessionId,
      buildSessionEvents(
        outcome: outcome,
        results: results,
        progressRows: progressRows,
        masterySettings: masterySettings,
      ),
    );
    return outcome;
  }

  /// Pure translation of a session outcome into ledger events, using the
  /// pre-apply [progressRows] to reconstruct before-values:
  /// - target increases carry the old and new per-set value;
  /// - masteries carry the mastery target that was met;
  /// - activations carry the mastered exercise that unlocked them and the
  ///   starting target of the new move.
  static List<ProgressionEventInput> buildSessionEvents({
    required SessionProgressionOutcome outcome,
    required List<SessionExerciseResult> results,
    required Map<String, ExerciseProgress> progressRows,
    MasteryTargetSettings masterySettings = MasteryTargetSettings.defaults,
  }) {
    final trackByExercise = {
      for (final result in results)
        if (result.trackId != null) result.exercise.id: result.trackId,
    };
    final trackByCategory = {
      for (final result in results)
        if (result.trackId != null &&
            result.exercise.skillCategoryId.isNotEmpty)
          result.exercise.skillCategoryId: result.trackId,
    };
    final events = <ProgressionEventInput>[];

    for (final entry in outcome.targetChanges.entries) {
      final exercise = ExerciseCatalog.findById(entry.key);
      if (exercise == null) continue;

      // An accessory's target is read its own way — the catalog formula
      // until auto progression has moved it — so the event says what the
      // user was actually working to.
      final before = exercise.isLibrary
          ? accessoryTargetFor(exercise, progress: progressRows[entry.key])
          : currentTargetForExercise(
              exercise,
              progress: progressRows[entry.key],
              masterySettings: masterySettings,
            );
      // A target that only took the user's own weight as its baseline is not
      // progress, so it is not an event: nothing to celebrate, nothing to
      // roll back.
      if (entry.value.value == before.value && !entry.value.weightStepped) {
        continue;
      }
      // A managed accessory's weight step travels on the same event: the
      // load it was at and the load it goes to, so the finish can show the
      // weight moving the way it shows the reps moving.
      events.add(
        ProgressionEventInput(
          exerciseId: entry.key,
          trackId: trackByExercise[entry.key],
          kind: ProgressionEventKind.targetIncrease,
          valueFrom: before.value,
          valueTo: entry.value.value,
          targetSets: entry.value.sets,
          weightFrom: entry.value.weightStepped ? (before.weightKg ?? 0) : null,
          weightTo: entry.value.weightStepped ? entry.value.weightKg : null,
        ),
      );
    }

    final masteredIds = [
      for (final entry in outcome.statusChanges.entries)
        if (entry.value == ExerciseStatus.mastered) entry.key,
    ];
    for (final exerciseId in masteredIds) {
      final exercise = ExerciseCatalog.findById(exerciseId);
      if (exercise == null) continue;

      final mastery = masteryTargetForExercise(
        exercise,
        progress: progressRows[exerciseId],
        masterySettings: masterySettings,
      );
      events.add(
        ProgressionEventInput(
          exerciseId: exerciseId,
          // Backfilled masteries (steps a jump left behind) were not in the
          // session's results, so their track comes from their category.
          trackId: trackByExercise[exerciseId] ??
              trackByCategory[exercise.skillCategoryId],
          kind: ProgressionEventKind.mastered,
          valueFrom: outcome.previousStatuses[exerciseId]?.index,
          valueTo: mastery.value,
          targetSets: mastery.sets,
        ),
      );

      // The activation this mastery caused, if any.
      final nextId = outcome.activationsByMastered[exerciseId];
      final next = nextId == null ? null : ExerciseCatalog.findById(nextId);
      if (next != null) {
        events.add(
          ProgressionEventInput(
            exerciseId: next.id,
            trackId: trackByExercise[exerciseId],
            kind: ProgressionEventKind.activated,
            relatedExerciseId: exerciseId,
            valueTo: initialTargetValueForExercise(next),
            targetSets: initialTargetSets,
          ),
        );
      }
    }

    // Manual fast-forwards activate a destination without the ordinary
    // adjacent mastery relationship. valueFrom marks this as an exercise
    // change for the post-workout animation and carries the old target.
    for (final entry in outcome.shortcutActivationsBySource.entries) {
      final next = ExerciseCatalog.findById(entry.value);
      final source = ExerciseCatalog.findById(entry.key);
      if (next == null || source == null) continue;
      final sourceTarget = currentTargetForExercise(
        source,
        progress: progressRows[source.id],
        masterySettings: masterySettings,
      );
      events.add(
        ProgressionEventInput(
          exerciseId: next.id,
          trackId: trackByExercise[next.id] ?? trackByExercise[source.id],
          kind: ProgressionEventKind.activated,
          relatedExerciseId: source.id,
          valueFrom: sourceTarget.value,
          valueTo: initialTargetValueForExercise(next),
          targetSets: initialTargetSets,
        ),
      );
    }

    // Forks the user has to decide, surfaced in the what-changed feed.
    for (final exerciseId in outcome.branchChoicesNeeded) {
      events.add(
        ProgressionEventInput(
          exerciseId: exerciseId,
          trackId: trackByExercise[exerciseId],
          kind: ProgressionEventKind.branchChoice,
        ),
      );
    }

    return events;
  }

  // ── Deletion rollback ─────────────────────────────────────────────
  //
  // Workout history and progression state are related but not the same:
  // deleting a session only reverses its progression effects when it is the
  // most recent progression result of its track. A later result in the same
  // track preserves everything — deleting an old workout must never relock
  // exercises or rewrite later sessions.

  /// Splits a deleted session's events into reversible and preserved, by
  /// checking each event's track (or its exercise, for legacy events without
  /// a track) for later progression results. Fetch this BEFORE deleting the
  /// session — its events cascade away with it.
  Future<SessionRollbackAssessment> assessSessionRollback({
    required String userId,
    required String sessionId,
    required DateTime sessionFinishedAt,
  }) async {
    final events = await _eventService.fetchForSession(userId, sessionId);
    final progressionEvents = [
      for (final event in events)
        if (event.kind == ProgressionEventKind.targetIncrease ||
            event.kind == ProgressionEventKind.mastered ||
            event.kind == ProgressionEventKind.activated)
          event,
    ];
    if (progressionEvents.isEmpty) {
      return const SessionRollbackAssessment(
        reversible: [],
        preserved: [],
      );
    }

    // One later-result check per track (or per exercise when no track).
    final blockedKeys = <String>{};
    final checkedKeys = <String>{};
    for (final event in progressionEvents) {
      final key = _rollbackScopeKey(event);
      if (!checkedKeys.add(key)) continue;

      final hasLater = await _logService.hasLaterProgressionResult(
        userId,
        trackId: event.trackId,
        exerciseId: event.trackId == null ? event.exerciseId : null,
        after: sessionFinishedAt,
        excludeSessionId: sessionId,
      );
      if (hasLater) blockedKeys.add(key);
    }

    return splitReversibleEvents(
      events: progressionEvents,
      isBlocked: (event) => blockedKeys.contains(_rollbackScopeKey(event)),
    );
  }

  /// Pure partition of a session's progression events by a blocked test —
  /// separated from the queries so the rule is testable.
  static SessionRollbackAssessment splitReversibleEvents({
    required List<ProgressionEvent> events,
    required bool Function(ProgressionEvent event) isBlocked,
  }) {
    final reversible = <ProgressionEvent>[];
    final preserved = <ProgressionEvent>[];
    for (final event in events) {
      (isBlocked(event) ? preserved : reversible).add(event);
    }
    return SessionRollbackAssessment(
      reversible: reversible,
      preserved: preserved,
    );
  }

  /// What undoing each event means:
  /// - a target increase restores the target to its before-value;
  /// - a mastery restores the status it replaced — active for an ordinary
  ///   mastery (the stored target was untouched by mastering, so it resumes
  ///   where it was), inactive for a step a jump's mastery backfilled;
  /// - an activation returns the unlocked exercise to inactive, removing it
  ///   from future workouts.
  static List<RollbackAction> rollbackActionsFor(
    List<ProgressionEvent> events,
  ) {
    final actions = <RollbackAction>[];
    for (final event in events) {
      switch (event.kind) {
        case ProgressionEventKind.targetIncrease:
          if (event.valueFrom != null) {
            actions.add(RollbackAction.target(
              exerciseId: event.exerciseId,
              targetSets: event.targetSets ?? initialTargetSets,
              targetValue: event.valueFrom!,
            ));
          }
        case ProgressionEventKind.mastered:
          actions.add(RollbackAction.status(
            exerciseId: event.exerciseId,
            status: event.valueFrom != null &&
                    event.valueFrom! >= 0 &&
                    event.valueFrom! < ExerciseStatus.values.length
                ? ExerciseStatus.values[event.valueFrom!]
                : ExerciseStatus.active,
          ));
        case ProgressionEventKind.activated:
          actions.add(RollbackAction.status(
            exerciseId: event.exerciseId,
            status: ExerciseStatus.inactive,
          ));
        case ProgressionEventKind.personalBest:
        case ProgressionEventKind.branchChoice:
          break; // Nothing was written to progression state.
        case ProgressionEventKind.loadIncrease:
          // Approved by the user, never by a session, so no workout carries
          // it and deleting one cannot reach it.
          break;
      }
    }
    return actions;
  }

  /// Applies the reversals for [events]. Call after the session was deleted.
  Future<void> reverseSessionEvents({
    required String userId,
    required List<ProgressionEvent> events,
  }) async {
    for (final action in rollbackActionsFor(events)) {
      if (action.status != null) {
        await _progressService.upsert(
          userId,
          action.exerciseId,
          action.status!,
        );
      }
      if (action.targetValue != null) {
        await _progressService.upsertTarget(
          userId,
          action.exerciseId,
          targetSets: action.targetSets!,
          targetValue: action.targetValue!,
        );
      }
    }
  }

  static String _rollbackScopeKey(ProgressionEvent event) =>
      event.trackId ?? 'exercise:${event.exerciseId}';
}

/// A deleted session's progression events split by rollback eligibility:
/// [reversible] events get undone; [preserved] events stay because later
/// workouts in their track depend on them.
class SessionRollbackAssessment {
  final List<ProgressionEvent> reversible;
  final List<ProgressionEvent> preserved;

  const SessionRollbackAssessment({
    required this.reversible,
    required this.preserved,
  });

  bool get hasProgression => reversible.isNotEmpty || preserved.isNotEmpty;
}

/// One reversal step: a status restore, a target restore, or both.
class RollbackAction {
  final String exerciseId;
  final ExerciseStatus? status;
  final int? targetSets;
  final int? targetValue;

  const RollbackAction.status({
    required this.exerciseId,
    required ExerciseStatus this.status,
  })  : targetSets = null,
        targetValue = null;

  const RollbackAction.target({
    required this.exerciseId,
    required int this.targetSets,
    required int this.targetValue,
  }) : status = null;
}

/// How a mastered exercise's fork was decided: a successor to activate
/// (optionally with a branch to persist on its skill track), a user choice
/// to request, or nothing (end of path).
class _SuccessorResolution {
  final String? nextExerciseId;
  final String? persistCategoryId;
  final String? persistBranchId;
  final bool choiceNeeded;

  const _SuccessorResolution({
    required this.nextExerciseId,
    this.persistCategoryId,
    this.persistBranchId,
  }) : choiceNeeded = false;

  const _SuccessorResolution.none()
      : nextExerciseId = null,
        persistCategoryId = null,
        persistBranchId = null,
        choiceNeeded = false;

  const _SuccessorResolution.choice()
      : nextExerciseId = null,
        persistCategoryId = null,
        persistBranchId = null,
        choiceNeeded = true;
}
