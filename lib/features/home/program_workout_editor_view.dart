import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/polished.dart';
import '../../core/widgets/reorder_exercises_page.dart';
import '../../data/catalog/exercise_catalog.dart';
import '../../data/catalog/skill_category_catalog.dart';
import '../../data/models/equipment_model.dart';
import '../../data/models/exercise_model.dart';
import '../../data/models/exercise_progress_model.dart';
import '../../data/models/skill_track_model.dart';
import '../../data/models/training_program_model.dart';
import '../../data/services/analytics_service.dart';
import '../../data/services/auth_service.dart';
import '../../data/services/exercise_progression_service.dart';
import '../../data/services/progress_service.dart';
import '../../data/services/skill_track_service.dart';
import '../../data/services/training_program_service.dart';
import '../exercises/exercise_detail_view.dart';
import '../exercises/exercise_picker_view.dart';
import '../progress/widgets/skill_tree_confirm.dart';
import 'add_progression_view.dart';
import 'program_day_items.dart';
import 'program_skill_wheel_view.dart';

/// Destructive action colour, matching the design's red.
const _dangerRed = Color(0xFFFF6B57);

/// Full-page editor for one workout type: the schedule is stated once at the
/// top, then it's just the exercise list every scheduled day shares. Each row
/// opens its own options — edit its progression, reorder, remove — every
/// edit saves itself, and Add exercise asks which
/// kind first: a skill tree's exercise, picked from the trees not in training, or an accessory,
/// picked in the exercise search.
class ProgramWorkoutEditorView extends StatefulWidget {
  final TrainingSessionType sessionType;
  final TrainingProgramType programType;
  final Map<TrainingTrack, String> branchSelections;
  final Map<String, ExerciseStatus> progressMap;
  final Map<String, dynamic> sessionItemsConfig;
  final EquipmentAnswer equipment;

  /// The program's skill tracks — the default day is built from these, so
  /// the editor opens on the session the user actually trains rather than
  /// the legacy lane defaults.
  final List<SkillTrack> skillTracks;
  final Future<void> Function(Map<String, dynamic> sessionItemsConfig) onSave;

  const ProgramWorkoutEditorView({
    super.key,
    required this.sessionType,
    required this.programType,
    required this.branchSelections,
    required this.progressMap,
    required this.sessionItemsConfig,
    this.equipment = EquipmentAnswer.fullGym,
    this.skillTracks = const [],
    required this.onSave,
  });

  @override
  State<ProgramWorkoutEditorView> createState() =>
      _ProgramWorkoutEditorViewState();
}

class _ProgramWorkoutEditorViewState extends State<ProgramWorkoutEditorView> {
  final _programService = TrainingProgramService();

  late List<ProgramDayItem> _items;

  /// The plan as last written, this workout's list included — what the next
  /// save builds on and what a re-read of the day reads.
  late Map<String, dynamic> _config = widget.sessionItemsConfig;

  /// The list as last saved. A save that finds the list equal to it has
  /// nothing to write.
  late String _savedSerialized;

  /// Saves run one after another: each edit queues one, and a queued save
  /// writes whatever the list is by the time its turn comes.
  Future<void> _saveChain = Future.value();
  bool _saving = false;

  /// Whether the list on screen differs from the one last written: a save
  /// is on its way, or the last one failed.
  bool get _unsaved => _serialized() != _savedSerialized;

  /// Trees paused for a save whose plan then failed to write. Leaving
  /// without that save resumes them, so the wheel and the plan agree.
  final _pausedUnsaved = <String>{};

  /// Back was pressed and is being answered; a second press waits its turn.
  bool _leaving = false;

  /// Back has been waiting on a save long enough to say so.
  bool _showSaving = false;

  /// How long a save may take before it counts as failed. Without a limit
  /// a request that hangs would hold Back for as long as it did.
  static const saveTimeout = Duration(seconds: 10);

  /// How long Back waits before saying it is saving: an ordinary save is
  /// over before the words would be read.
  static const _savingNoteDelay = Duration(milliseconds: 500);

  /// Live copies of the parent's progress and tracks — re-fetched after the
  /// user edits a progression in its tree, so the day re-reads fresh state.
  late Map<String, ExerciseStatus> _progress = widget.progressMap;
  late List<SkillTrack> _skillTracks = widget.skillTracks;

  /// exercise id → whether the user has turned auto progression off. Only
  /// what they have said is here; everything else is the default, on.
  Map<String, bool> _autoProgression = const {};

  String get _typeName => programWorkoutTypeName(widget.sessionType);

  /// The exercise ids of the list as last saved, in order — what the next
  /// save is measured against.
  late List<String> _savedExerciseIds;

  @override
  void initState() {
    super.initState();
    AnalyticsService.screen('program_workout_editor', properties: {
      'session_type': widget.sessionType.dbValue,
    });
    _items = _loadDay();
    _savedSerialized = _serialized();
    _savedExerciseIds = _exerciseIds();
    _loadAutoProgression();
  }

  List<String> _exerciseIds() =>
      [for (final item in _items) item.exerciseId ?? item.id];

  List<ProgramDayItem> _loadDay() => ProgramSessionPlan.loadDay(
        service: _programService,
        sessionItemsConfig: _config,
        programType: widget.programType,
        sessionType: widget.sessionType,
        branchSelections: widget.branchSelections,
        progressMap: _progress,
        skillTracks: _skillTracks,
        equipment: widget.equipment,
      );

  String _serialized() => jsonEncode(ProgramSessionPlan.serializeDay(_items));

  /// Every edit saves itself: there is no Save to press and nothing to
  /// discard. Called after each change to the list.
  void _edited() {
    _saveChain = _saveChain.then((_) => _saveNow());
  }

  Future<void> _saveNow() async {
    final serialized = _serialized();
    if (serialized == _savedSerialized) return;
    final exerciseIds = _exerciseIds();
    if (mounted) setState(() => _saving = true);

    // One list per workout type: every day running this session shares it.
    final config = Map<String, dynamic>.from(_config);
    writeProgramDayConfig(
      config,
      widget.sessionType,
      ProgramSessionPlan.serializeDay(_items),
    );

    try {
      // A progression taken off the list stops its tree, the way Stop
      // training on the wheel does — unless another workout still runs it.
      // Paused first: a plan that then fails to save still reads without
      // the tree, and the retry only has the plan left to write.
      await () async {
        await _pauseTreesLeft(config);
        await widget.onSave(config);
      }()
          .timeout(saveTimeout);
      _config = config;
      _captureSaved(before: _savedExerciseIds, after: exerciseIds);
      _savedSerialized = serialized;
      _savedExerciseIds = exerciseIds;
      _pausedUnsaved.clear();
    } catch (error, stackTrace) {
      debugPrint('Failed to save $_typeName: $error\n$stackTrace');
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                "Couldn't save $_typeName. Check your connection and try "
                'again.',
              ),
              action: SnackBarAction(label: 'Retry', onPressed: _edited),
            ),
          );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Pauses every tree the saved plan leaves untrained, so the skill wheel
  /// stops calling it active. The tracks here are updated too: the day
  /// re-reads against them should the save fail and the user try again.
  Future<void> _pauseTreesLeft(Map<String, dynamic> config) async {
    final left = _programService.treesLeftBySavedDay(
      programType: widget.programType,
      sessionType: widget.sessionType,
      sessionItemsConfig: config,
      skillTracks: _skillTracks,
    );
    // Most saves leave every tree where it was: nothing to pause, and no
    // session needed to find that out.
    if (left.isEmpty) return;

    final userId = AuthService().currentUser?.id;
    if (userId == null) return;
    for (final skillCategoryId in left) {
      await SkillTrackService().setIncluded(
        userId,
        skillCategoryId,
        included: false,
      );
      AnalyticsService.capture('progression_stopped', properties: {
        'skill_tree_id': skillCategoryId,
        'source': 'workout_editor_remove',
      });
    }
    if (left.isNotEmpty) {
      _pausedUnsaved.addAll(left);
      _skillTracks = [
        for (final track in _skillTracks)
          left.contains(track.skillCategoryId)
              ? track.copyWith(included: false)
              : track,
      ];
    }
  }

  /// What this save changed about the day, as a diff against the list as
  /// it was last saved: which exercises came, which went, whether the
  /// survivors moved. One event per save keeps the count honest — a row
  /// added then removed before saving was never a change.
  void _captureSaved({
    required List<String> before,
    required List<String> after,
  }) {
    final added = after.where((id) => !before.contains(id)).toList();
    final removed = before.where((id) => !after.contains(id)).toList();
    final keptBefore = before.where(after.contains).toList();
    final keptAfter = after.where(before.contains).toList();
    var reordered = false;
    for (var i = 0; i < keptBefore.length; i++) {
      if (keptBefore[i] != keptAfter[i]) {
        reordered = true;
        break;
      }
    }
    AnalyticsService.capture('program_workout_edited', properties: {
      'session_type': widget.sessionType.dbValue,
      'program_type': widget.programType.dbValue,
      'exercise_count': after.length,
      'added_count': added.length,
      'removed_count': removed.length,
      'added_exercise_ids': added,
      'removed_exercise_ids': removed,
      'reordered': reordered,
    });
  }

  void _removeItem(String id) {
    setState(() => _items.removeWhere((item) => item.id == id));
    _edited();
  }

  ProgramDayItem _itemFor(Exercise exercise) => ProgramDayItem(
        id: newProgramItemId(),
        kind: ProgramDayItemKind.exercise,
        name: exercise.name,
        exerciseId: exercise.id,
      );

  /// Add exercise asks which kind first: a skill tree's exercise, which
  /// progresses on its own, or an accessory, which stays what it is. The
  /// two are picked in different places, and saying so here is what keeps
  /// a tree's exercise from coming back as an accessory by accident.
  Future<void> _openAdd() async {
    final kind = await showModalBottomSheet<_AddKind>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (_) => const _AddKindSheet(),
    );
    if (kind == null || !mounted) return;

    AnalyticsService.capture('program_workout_add_opened', properties: {
      'session_type': widget.sessionType.dbValue,
      'kind': kind.name,
    });
    switch (kind) {
      case _AddKind.progression:
        await _openAddProgression();
      case _AddKind.accessory:
        await _openAddPicker();
    }
  }

  /// A skill tree's exercise is picked from the trees not being trained:
  /// a list of them, then the chosen tree on its own. What comes back is the tree and the exercise it
  /// now trains; its row joins this list, or — for a tree already here —
  /// takes the place of the row it had.
  Future<void> _openAddProgression() async {
    final pick = await Navigator.of(context).push<SkillWheelPick>(
      MaterialPageRoute(
        builder: (_) => const AddProgressionView(),
      ),
    );
    if (pick == null || !mounted) return;

    // The wheel may have started the tree or moved its step: the tracks and
    // statuses this list reads against are stale until re-read. A failed
    // read still adds the row — the pick itself says what it is.
    final userId = AuthService().currentUser?.id;
    if (userId != null) {
      try {
        final results = await Future.wait([
          ProgressService().fetchAll(userId),
          SkillTrackService().fetchAll(userId),
        ]);
        if (!mounted) return;
        final progress = results[0] as List<ExerciseProgress>;
        _progress = {for (final row in progress) row.exerciseId: row.status};
        _skillTracks = results[1] as List<SkillTrack>;
      } catch (error, stackTrace) {
        debugPrint('Failed to refresh after adding a progression: '
            '$error\n$stackTrace');
        if (!mounted) return;
      }
    }

    final exercise = ExerciseCatalog.findById(pick.exerciseId);
    String? branchId;
    for (final track in _skillTracks) {
      if (track.skillCategoryId == pick.skillCategoryId) {
        branchId = track.branchId;
      }
    }
    final item = ProgramDayItem(
      id: 'track-${pick.skillCategoryId}-${pick.exerciseId}',
      kind: ProgramDayItemKind.progression,
      name: exercise?.name ??
          SkillCategoryCatalog.findById(pick.skillCategoryId)?.title ??
          'Skill tree',
      skillCategoryId: pick.skillCategoryId,
      branchId: branchId ?? exercise?.branchId,
      exerciseId: pick.exerciseId,
    );

    setState(() {
      final existing = _items.indexWhere(
        (row) =>
            row.kind == ProgramDayItemKind.progression &&
            row.skillCategoryId == pick.skillCategoryId,
      );
      if (existing >= 0) {
        _items[existing] = item;
      } else {
        _items.add(item);
      }
    });
    _edited();
  }

  /// The accessory side of Add exercise: the exercise search; picks
  /// accumulate and append all at once.
  Future<void> _openAddPicker() async {
    final picked = await Navigator.of(context).push<List<Exercise>>(
      MaterialPageRoute(
        builder: (_) => ExercisePickerView(
          excludedIds: {
            for (final item in _items)
              if (item.exerciseId != null) item.exerciseId!,
          },
          progressMap: _progress,
        ),
      ),
    );
    if (picked == null || picked.isEmpty || !mounted) return;

    setState(() => _items.addAll(picked.map(_itemFor)));
    _edited();
  }

  Exercise? _exerciseFor(ProgramDayItem item) => item.exerciseId == null
      ? null
      : ExerciseCatalog.findById(item.exerciseId!);

  /// The exercise's own page — how to perform it and its history both live
  /// there, which is why the row's menu no longer duplicates them.
  Future<void> _openItemDetail(ProgramDayItem item) async {
    final exercise = _exerciseFor(item);
    if (exercise == null) return;

    await openExerciseDetailView<void>(
      context,
      exercise: exercise,
      skillCategoryId: item.skillCategoryId,
    );
  }

  /// Back while a save is still on its way: the pop waits for it, so the
  /// Program tab re-reads a plan that has landed. A save that failed holds
  /// the page instead: the user tries again, or leaves knowing the edit is
  /// not kept.
  Future<void> _onPopInvoked(bool didPop, Object? result) async {
    if (didPop || _leaving) return;
    _leaving = true;
    try {
      await _waitSaying(_saveChain);
      while (true) {
        if (!mounted) return;
        if (!_unsaved) break;
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        final retry = await showSkillTreeConfirm(
          context,
          icon: Icons.cloud_off_rounded,
          caution: true,
          title: 'Your changes to $_typeName aren’t saved',
          body: const [
            TextSpan(
              text: 'Check your connection and try again, or leave '
                  'without them.',
            ),
          ],
          confirmLabel: 'Try again',
          cancelLabel: 'Leave',
          dismissible: false,
        );
        if (!mounted) return;
        if (!retry) {
          await _waitSaying(_resumePausedTrees());
          break;
        }
        _edited();
        await _waitSaying(_saveChain);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      Navigator.of(context).pop();
    } finally {
      _leaving = false;
    }
  }

  /// Waits for [work] with Back held, and says "Saving" beside the chevron
  /// once the wait is long enough to be noticed.
  Future<void> _waitSaying(Future<void> work) async {
    final note = Timer(_savingNoteDelay, () {
      if (mounted) setState(() => _showSaving = true);
    });
    try {
      await work;
    } finally {
      note.cancel();
      if (mounted && _showSaving) setState(() => _showSaving = false);
    }
  }

  /// Leaving without the failed save: the trees it paused go back to
  /// training, since the plan that is kept still lists their exercises.
  Future<void> _resumePausedTrees() async {
    if (_pausedUnsaved.isEmpty) return;
    AnalyticsService.capture('program_workout_edit_abandoned', properties: {
      'session_type': widget.sessionType.dbValue,
    });
    final userId = AuthService().currentUser?.id;
    if (userId == null) return;
    for (final skillCategoryId in _pausedUnsaved.toList()) {
      try {
        await SkillTrackService()
            .setIncluded(userId, skillCategoryId, included: true)
            .timeout(saveTimeout);
        _pausedUnsaved.remove(skillCategoryId);
      } catch (error, stackTrace) {
        debugPrint('Failed to resume $skillCategoryId: $error\n$stackTrace');
      }
    }
  }

  /// The back chevron: same wait as the system gesture, via maybePop so
  /// PopScope gets to hold it.
  void _onBack() => Navigator.of(context).maybePop();

  /// Options for one row: what you can do to the workout. Reading about the
  /// exercise is a tap on its name instead.
  Future<void> _openItemActions(ProgramDayItem item) async {
    final action = await showModalBottomSheet<_ItemAction>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (_) => _ItemMenuSheet(
        title: item.name,
        subtitle: _itemSubtitle(item),
        isProgression: item.kind == ProgramDayItemKind.progression,
        canReorder: _items.length > 1,
        autoProgression: _autoProgressionFor(item),
        autoProgressionEditable: switch (_accessoryExercise(item)) {
          final exercise? =>
            ExerciseProgressionService.supportsAutoProgression(exercise),
          null => false,
        },
        onAutoProgressionChanged: (enabled) =>
            _setAutoProgression(item, enabled),
      ),
    );
    if (action == null || !mounted) return;

    switch (action) {
      case _ItemAction.editProgression:
        await _openProgressionEditor(item);
      case _ItemAction.reorder:
        await _openReorder();
      case _ItemAction.remove:
        _removeItem(item.id);
    }
  }

  /// "Edit progression" — the skill wheel flown straight into this item's
  /// tree, where the current step and branch live. On return the day is
  /// re-read with fresh progress, so a moved progression shows its new step
  /// and a stopped one is gone.
  Future<void> _openProgressionEditor(ProgramDayItem item) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProgramSkillWheelView(
          initialCategoryId: item.skillCategoryId,
          // This row's tree and nothing else: no neighbours to wander into,
          // and back returns to this list.
          isolatedTree: true,
          source: 'workout_editor',
        ),
      ),
    );
    // The re-read is of the saved plan: let a save still on its way land.
    await _saveChain;
    if (!mounted) return;

    final userId = AuthService().currentUser?.id;
    if (userId == null) return;

    try {
      final results = await Future.wait([
        ProgressService().fetchAll(userId),
        SkillTrackService().fetchAll(userId),
      ]);
      if (!mounted) return;
      final progress = results[0] as List<ExerciseProgress>;
      final tracks = results[1] as List<SkillTrack>;
      setState(() {
        _progress = {for (final row in progress) row.exerciseId: row.status};
        _skillTracks = tracks;
        _items = _loadDay();
        // The re-read is the saved day, just resolved against fresh progress
        // — it must not count as an edit.
        _savedSerialized = _serialized();
        _savedExerciseIds = _exerciseIds();
      });
    } catch (error, stackTrace) {
      debugPrint('Failed to refresh after editing a progression: '
          '$error\n$stackTrace');
    }
  }

  /// Reads which accessories the user has taken off auto progression. Until
  /// it lands every accessory reads as managed, which is the default anyway,
  /// so the sheet is never wrong for long and never blocks on a fetch.
  Future<void> _loadAutoProgression() async {
    try {
      // Everything is inside the guard, the session lookup included: the page
      // opens with or without this, so nothing here may take it down.
      final userId = AuthService().currentUser?.id;
      if (userId == null) return;
      final rows = await ProgressService().fetchAll(userId);
      if (!mounted) return;
      setState(() {
        _autoProgression = {
          for (final row in rows)
            if (row.autoProgression != null)
              row.exerciseId: row.autoProgression!,
        };
      });
    } catch (error, stackTrace) {
      debugPrint('Failed to read auto progression: $error\n$stackTrace');
    }
  }

  /// The catalog exercise behind an accessory row, or null for a progression
  /// (its tree owns the exercise) and for a row whose movement is unknown.
  Exercise? _accessoryExercise(ProgramDayItem item) {
    if (item.kind == ProgramDayItemKind.progression) return null;
    final exerciseId = item.exerciseId;
    return exerciseId == null ? null : ExerciseCatalog.findById(exerciseId);
  }

  /// Whether Forma is managing this row between sessions. A progression
  /// always is; an accessory is unless it cannot be, or the user said stop.
  bool _autoProgressionFor(ProgramDayItem item) {
    final exercise = _accessoryExercise(item);
    if (exercise == null) return item.kind == ProgramDayItemKind.progression;
    if (!ExerciseProgressionService.supportsAutoProgression(exercise)) {
      return false;
    }
    return _autoProgression[exercise.id] ?? true;
  }

  Future<void> _setAutoProgression(ProgramDayItem item, bool enabled) async {
    final exercise = _accessoryExercise(item);
    if (exercise == null) return;
    setState(
        () => _autoProgression = {..._autoProgression, exercise.id: enabled});

    try {
      final userId = AuthService().currentUser?.id;
      if (userId == null) return;
      await ProgressService().setAutoProgression(
        userId,
        exercise.id,
        enabled: enabled,
      );
      AnalyticsService.capture('auto_progression_toggled', properties: {
        'exercise_id': exercise.id,
        'enabled': enabled,
        'session_type': widget.sessionType.dbValue,
      });
    } catch (error, stackTrace) {
      // Put the switch back rather than show a saved setting that is not.
      if (mounted) {
        setState(() =>
            _autoProgression = {..._autoProgression, exercise.id: !enabled});
      }
      debugPrint('Failed to save auto progression: $error\n$stackTrace');
    }
  }

  Future<void> _openReorder() async {
    if (_items.length < 2) return;

    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ReorderExercisesPage(
          sections: [
            ReorderExercisesSection(
              entries: [
                for (final item in _items)
                  ReorderExerciseEntry(
                    id: item.id,
                    name: item.name,
                    icon: programPatternIcon(item.category),
                  ),
              ],
            ),
          ],
          // Saved as each drag lands, like every other edit here.
          onChanged: (order) {
            if (!mounted || order.isEmpty) return;
            final byId = {for (final item in _items) item.id: item};
            setState(() {
              _items = [
                for (final id in order.first)
                  if (byId[id] != null) byId[id]!,
              ];
            });
            _edited();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // The bottom inset is, inside the tab shell, the tab bar as well as the
    // home indicator — the list keeps that much clear under its last row.
    final bottomInset = MediaQuery.of(context).padding.bottom;
    final listBottomPadding = bottomInset + 32;

    return PopScope(
      canPop: !_saving && !_unsaved,
      onPopInvokedWithResult: _onPopInvoked,
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: SafeArea(
          bottom: false,
          child: Stack(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    // The back chevron's 44pt hit area carries 9pt above
                    // the glyph, so the header's own top inset drops from 14
                    // to 5 and the glyph stays where it was.
                    padding: const EdgeInsets.fromLTRB(22, 5, 22, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Pressable(
                              semanticLabel: 'Back',
                              onTap: _onBack,
                              child: const Padding(
                                // 44pt hit area around a 26pt glyph.
                                padding: EdgeInsets.only(
                                  right: 18,
                                  bottom: 9,
                                  top: 9,
                                ),
                                child: Icon(
                                  Icons.chevron_left_rounded,
                                  size: 26,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                            // Back is waiting on a save: say so, or the
                            // chevron reads as broken.
                            if (_showSaving)
                              Semantics(
                                liveRegion: true,
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                    SizedBox(width: 8),
                                    Text(
                                      'Saving…',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 1),
                        Text(
                          programWorkoutDayName(widget.sessionType),
                          style: const TextStyle(
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                            letterSpacing: -0.9,
                            height: 1.05,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      // Always scrollable: a list that just fits the screen
                      // still gives under the thumb, rather than reading as
                      // stuck the moment removing a row makes it fit.
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding:
                          EdgeInsets.fromLTRB(22, 4, 22, listBottomPadding),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_items.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 18),
                              child: Text(
                                'Nothing planned for $_typeName yet — add your '
                                'first exercise below.',
                                style: const TextStyle(
                                  fontSize: 14,
                                  color: AppColors.textSecondary,
                                  height: 1.55,
                                ),
                              ),
                            )
                          else
                            for (final item in _items)
                              _ItemRow(
                                item: item,
                                onOptions: () => _openItemActions(item),
                                onOpenDetail: _exerciseFor(item) == null
                                    ? null
                                    : () => _openItemDetail(item),
                              ),
                          _AddExerciseRow(onTap: _openAdd),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Where the exercise came from — the tree that schedules it and advances
  /// it on its own, or the user adding it by hand. That is what decides how
  /// the row behaves, so it is what the row says.
  String _itemSubtitle(ProgramDayItem item) {
    if (item.kind != ProgramDayItemKind.progression) {
      return 'Accessory exercise';
    }

    final category = item.skillCategoryId == null
        ? null
        : SkillCategoryCatalog.findById(item.skillCategoryId!);
    if (category == null) return 'Skill tree progression';
    return '${category.title} progression';
  }
}

/// One exercise in the workout: name, where it came from, and a single options
/// button — everything else lives in the sheet behind it.
class _ItemRow extends StatelessWidget {
  final ProgramDayItem item;
  final VoidCallback onOptions;

  /// Opens the exercise's own page. Null for the rare item whose exercise is
  /// not in the catalog — the name then behaves as plain text.
  final VoidCallback? onOpenDetail;

  const _ItemRow({
    required this.item,
    required this.onOptions,
    this.onOpenDetail,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.only(top: 15, bottom: 17),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.divider)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Only the name is the target — the rest of the row belongs
                // to the options button, and tapping a subtitle that merely
                // states where the exercise came from should do nothing.
                Pressable(
                  onTap: onOpenDetail,
                  child: Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                      letterSpacing: -0.25,
                      height: 1.25,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                _SourceChip(item: item),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Pressable(
            semanticLabel: 'Options for ${item.name}',
            onTap: onOptions,
            // The 32pt disc is the visual; the hit area is 44pt around it.
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.06),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.more_horiz_rounded,
                  size: 17,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Where the exercise came from, worn as a tag: an accent "progression" chip
/// linking it to its skill tree, or a muted "accessory" chip for supporting
/// work that nothing schedules or advances.
class _SourceChip extends StatelessWidget {
  final ProgramDayItem item;

  const _SourceChip({required this.item});

  @override
  Widget build(BuildContext context) {
    final fromTree = item.kind == ProgramDayItemKind.progression;
    final category = item.skillCategoryId == null
        ? null
        : SkillCategoryCatalog.findById(item.skillCategoryId!);
    final label = fromTree
        ? '${category?.title ?? 'Skill Tree'} Progression'
        : 'Accessory';
    final color = fromTree ? const Color(0xFF9DB9FF) : AppColors.textSecondary;

    return Container(
      padding: const EdgeInsets.fromLTRB(11, 5, 12, 5),
      decoration: BoxDecoration(
        color: fromTree
            ? AppColors.accentSoft
            : Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (fromTree)
            // The diagonal chain link of the reference design — Material only
            // draws it horizontal.
            Transform.rotate(
              angle: -math.pi / 4,
              child: Icon(Icons.link_rounded, size: 13, color: color),
            )
          else
            Icon(Icons.motion_photos_on_rounded, size: 12, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'RobotoMono',
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.3,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _ItemAction { editProgression, reorder, remove }

enum _AddKind { progression, accessory }

/// The row's options: what you can do to the workout. What the exercise *is*
/// belongs to its own page, which the row's name opens. A progression also
/// offers its tree — the progression itself is edited there, not here.
class _ItemMenuSheet extends StatefulWidget {
  final String title;
  final String subtitle;
  final bool isProgression;
  final bool canReorder;

  /// Whether Forma manages this exercise's reps and weight. A skill-tree
  /// step always does — its ladder is the whole point — so the row states
  /// that rather than hiding it.
  final bool autoProgression;

  /// Only a reps × weight accessory is the user's to decide. Everything else
  /// shows the row and cannot touch it.
  final bool autoProgressionEditable;
  final ValueChanged<bool> onAutoProgressionChanged;

  const _ItemMenuSheet({
    required this.title,
    required this.subtitle,
    required this.isProgression,
    required this.canReorder,
    required this.autoProgression,
    required this.autoProgressionEditable,
    required this.onAutoProgressionChanged,
  });

  @override
  State<_ItemMenuSheet> createState() => _ItemMenuSheetState();
}

class _ItemMenuSheetState extends State<_ItemMenuSheet> {
  late bool _autoProgression = widget.autoProgression;

  String get title => widget.title;
  String get subtitle => widget.subtitle;
  bool get isProgression => widget.isProgression;
  bool get canReorder => widget.canReorder;
  bool get autoProgression => _autoProgression;
  bool get autoProgressionEditable => widget.autoProgressionEditable;

  /// Flipped here and saved by the editor, so the switch answers at once and
  /// the sheet stays open — turning it off is not a reason to leave.
  void onAutoProgressionChanged(bool value) {
    setState(() => _autoProgression = value);
    widget.onAutoProgressionChanged(value);
  }

  @override
  Widget build(BuildContext context) {
    void pick(_ItemAction action) => Navigator.of(context).pop(action);

    return SheetShell(
      title: title,
      sub: subtitle,
      showClose: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SurfaceCard(
              clip: true,
              child: Column(
                children: [
                  if (isProgression)
                    _MenuRow(
                      label: 'Edit progression',
                      onTap: () => pick(_ItemAction.editProgression),
                    ),
                  _MenuRow(
                    label: 'Reorder exercises',
                    enabled: canReorder,
                    withDivider: isProgression,
                    onTap: () => pick(_ItemAction.reorder),
                  ),
                  _MenuRow(
                    label: 'Remove exercise',
                    danger: true,
                    withDivider: true,
                    onTap: () => pick(_ItemAction.remove),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SurfaceCard(
              child: _AutoProgressionRow(
                enabled: autoProgressionEditable,
                value: autoProgression,
                onChanged: onAutoProgressionChanged,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Auto progression, stated rather than buried: what Forma does to this
/// exercise between sessions, and — for a reps × weight accessory — the
/// switch that stops it.
class _AutoProgressionRow extends StatelessWidget {
  final bool enabled;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _AutoProgressionRow({
    required this.enabled,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 8, 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Auto progression',
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                    color:
                        enabled ? AppColors.textPrimary : AppColors.textMuted,
                    letterSpacing: -0.25,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Forma automatically manages your reps and weight as you '
                  'progress.',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.45,
                    color:
                        enabled ? AppColors.textSecondary : AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Switch(
            value: value,
            activeTrackColor: AppColors.accentPrimary,
            onChanged: enabled ? onChanged : null,
          ),
        ],
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  final String label;
  final bool danger;
  final bool enabled;
  final bool withDivider;
  final VoidCallback onTap;

  const _MenuRow({
    required this.label,
    this.danger = false,
    this.enabled = true,
    this.withDivider = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = !enabled
        ? AppColors.textMuted
        : danger
            ? _dangerRed
            : AppColors.textPrimary;

    return Pressable(
      onTap: enabled ? onTap : null,
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
        decoration: BoxDecoration(
          border: withDivider
              ? const Border(top: BorderSide(color: AppColors.divider))
              : null,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                  color: color,
                  letterSpacing: -0.25,
                ),
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: enabled ? AppColors.textMuted : AppColors.surface3,
            ),
          ],
        ),
      ),
    );
  }
}

class _AddExerciseRow extends StatelessWidget {
  final VoidCallback onTap;

  const _AddExerciseRow({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: const BoxDecoration(
                color: AppColors.accentSoft,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: const Icon(
                Icons.add_rounded,
                size: 16,
                color: AppColors.accentPrimary,
              ),
            ),
            const SizedBox(width: 8),
            const Text(
              'Add exercise',
              style: TextStyle(
                fontSize: 15.5,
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

/// The first question Add exercise asks: which kind. Each option says how
/// the exercise will behave once it is in the workout, which is the whole
/// difference between the two.
class _AddKindSheet extends StatelessWidget {
  const _AddKindSheet();

  @override
  Widget build(BuildContext context) {
    void pick(_AddKind kind) => Navigator.of(context).pop(kind);

    return SheetShell(
      title: 'Add exercise',
      showClose: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _AddKindOption(
              icon: Transform.rotate(
                angle: -math.pi / 4,
                child: const Icon(
                  Icons.link_rounded,
                  size: 16,
                  color: Color(0xFF9DB9FF),
                ),
              ),
              title: 'Skill tree progression',
              body: 'Add a new progression from a skill tree you’re not '
                  'training yet.',
              onTap: () => pick(_AddKind.progression),
            ),
            const SizedBox(height: 10),
            _AddKindOption(
              icon: const Icon(
                Icons.motion_photos_on_rounded,
                size: 15,
                color: AppColors.textSecondary,
              ),
              title: 'Accessory exercise',
              body: 'Any exercise from the library.',
              onTap: () => pick(_AddKind.accessory),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddKindOption extends StatelessWidget {
  final Widget icon;
  final String title;
  final String body;
  final VoidCallback onTap;

  const _AddKindOption({
    required this.icon,
    required this.title,
    required this.body,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    icon,
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                          letterSpacing: -0.25,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  body,
                  style: const TextStyle(
                    fontSize: 13.5,
                    height: 1.45,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          const Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: AppColors.textMuted,
          ),
        ],
      ),
    );
  }
}
