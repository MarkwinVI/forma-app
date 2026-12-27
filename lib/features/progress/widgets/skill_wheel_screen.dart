import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/polished.dart';
import '../../../core/widgets/tab_reset.dart';
import '../../../data/services/analytics_service.dart';
import '../../../data/models/workout_history_model.dart';
import '../performance_overview.dart';
import 'insights_panel.dart';
import 'skill_tree_confirm.dart';
import 'skill_tree_figure.dart';
import 'skill_tree_toast.dart';
import 'skill_wheel.dart';
import 'skill_wheel_panels.dart';

/// The whole Progress-tab wheel screen: header, the radial wheel, and the
/// panel below it — Insights on the overview (draggable up to cover
/// the wheel), the focused tree's step list otherwise: one media row per
/// step, with its thumbnail, name and status. Tapping a step — its row, or
/// its node on the wheel — opens a preview sheet: the demo, where the step
/// sits, its status, the best-workout bar, and Full details into the
/// exercise's page. The preview is read only; changing what is trained
/// lives behind Edit.
///
/// Editing is a mode of the same screen, not another page: the header's
/// Edit pill turns into Done, a hint strip under the title says what a tap
/// does now, the overview's panel becomes the list of
/// progressions, the title reads "Edit Skill Trees" or "Edit <tree>", and a
/// focused tree's rows end in radios. Tapping the step to train asks the question
/// that fits — start, switch, jump ahead, go back — saves, confirms with a
/// toast and leaves edit mode; tapping the step already being trained asks
/// to stop it. The Program tab opens the screen already in edit mode, and
/// its Done, or a saved edit, leaves the screen.
class SkillWheelScreen extends StatefulWidget {
  final List<WheelFamily> families;

  /// The best-workout numbers, by exercise id — the preview's bar and the
  /// mastered rows' "· 27 reps". A step without an entry shows its status
  /// alone.
  final Map<String, WheelStepStats> stepStats;
  final void Function(WheelNode node) onOpenExercise;

  /// Categories with a progression running — their curved names read blue
  /// on the wheel.
  final Set<String> activeCategoryIds;

  /// Trees behind an unmet prerequisite, with what unlocks them. They carry
  /// a padlock on the wheel and a lock note while focused.
  final Map<String, WheelTreeLock> treeLocks;

  /// Trends for the Insights sheet under the wheel. The sheet only mounts
  /// when this is set (Progress tab), and slides away in edit mode.
  final PerformanceOverview? performance;

  /// Saved workouts, for the sheet's Activity and Muscles worked sections.
  final List<PastWorkout> workouts;

  /// Draws the sheet's muscle map on the female figure.
  final bool femaleFigure;

  /// The app's idea of now (the dev clock can move it); the wall clock when
  /// left out.
  final DateTime? now;

  /// Whether this screen can change progressions: the header carries the
  /// Edit pill, and edit mode is reachable. Off, the wheel is a plain view.
  final bool editable;

  /// Open in edit mode — the Program tab's entry, where editing is the
  /// whole point of the visit.
  final bool startEditing;

  /// Whether the screen is on the tab the user is looking at. Leaving the
  /// tab ends edit mode: the wheel is met as a view on the way back, never
  /// as an edit left half-done.
  final bool isActive;

  /// What Done does for a host that pushed this screen as a route: leave
  /// it. Without this, Done just ends edit mode in place. A saved edit
  /// ends edit mode the same way.
  final VoidCallback? onDone;

  /// Makes the picked node the trained exercise of its tree — starting the
  /// tree's progression when it isn't running. Resolves true once the
  /// change is saved; false (the host having said why) keeps the screen in
  /// edit mode. Required when [editable].
  final Future<bool> Function(WheelFamily family, WheelNode node)? onTrainNode;

  /// Stops the focused tree's progression; true once saved. Required when
  /// [editable].
  final Future<bool> Function(WheelFamily family)? onStopTraining;

  /// Back affordance on the overview header (the wheel view itself), for
  /// hosts that push this screen as its own route.
  final VoidCallback? onBack;

  /// Where the screen is shown, for analytics: the Progress tab, or the
  /// Program tab and the surfaces that open the wheel from it.
  final String source;

  /// Fly into this category's tree on first build.
  final String? initialCategoryId;

  /// Backing out of a focused tree normally pulls out to the wheel overview.
  /// Hosts that open straight into one tree (a workout's Edit progression)
  /// set this so back leaves the screen entirely via [onBack] instead — the
  /// wheel overview would be a detour on the way back to where they came
  /// from.
  final bool exitOnTreeBack;

  /// Show [initialCategoryId]'s tree and nothing else: no neighbouring
  /// trees in the band, no swipe to another tree, no overview to pull out
  /// to — the screen opens on the tree and back ([onBack]) leaves it. For a
  /// host that has already settled which tree this visit is about.
  final bool isolatedTree;

  /// The visit is to add this tree's exercise to a workout: the title says
  /// "Add <tree>", and the Edit pill, which belongs to editing, stays
  /// away. The hint strip still says what a tap does.
  final bool adding;

  /// With [isolatedTree]: the step the tree opens on, instead of the one
  /// being trained — for a host that came from a particular exercise.
  final String? initialExerciseId;

  const SkillWheelScreen({
    super.key,
    required this.families,
    this.stepStats = const {},
    required this.onOpenExercise,
    this.activeCategoryIds = const {},
    this.treeLocks = const {},
    this.performance,
    this.workouts = const [],
    this.femaleFigure = false,
    this.now,
    this.editable = false,
    this.startEditing = false,
    this.isActive = true,
    this.onDone,
    this.onTrainNode,
    this.onStopTraining,
    this.onBack,
    this.source = 'progress_tab',
    this.initialCategoryId,
    this.exitOnTreeBack = false,
    this.isolatedTree = false,
    this.adding = false,
    this.initialExerciseId,
  });

  @override
  State<SkillWheelScreen> createState() => _SkillWheelScreenState();
}

class _SkillWheelScreenState extends State<SkillWheelScreen>
    with SingleTickerProviderStateMixin {
  final _wheelController = SkillWheelController();

  int? _sel;
  int _focus = 0;
  double _edgeDragDx = 0;
  bool _acting = false;

  /// Edit mode — on from the first frame for hosts that open into it.
  late bool _editing = widget.editable && widget.startEditing;

  // The Insights sheet: where it rests, how far it has been pulled up
  // (0 at rest, 1 covering the wheel), and whether it counts as open.
  final _sheetController = DraggableScrollableController();
  final _sheetLift = ValueNotifier<double>(0);
  final _activityKey = GlobalKey();
  double _sheetRest = 0.5;
  bool _sheetOpen = false;
  late final DateTime _openedAt = DateTime.now();

  // A focused tree's exercise list: a sheet resting under the tree figure
  // with its first rows showing, which rises over the figure as it is
  // scrolled or its handle is pulled.
  final _treeSheetController = DraggableScrollableController();
  double _treeSheetRest = 0.4;
  ScrollController? _treeListController;

  // The way between the wheel and an opened tree: 0 is the overview, 1 the
  // tree. On the way in the wheel flies into the tree and fades while the
  // tree's own figure settles in and its list rises from the bottom; the
  // way out is the same in reverse. [_treeIndex] is the tree that view
  // draws, kept through the way out, when no tree is in focus any more.
  late final AnimationController _treeT = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
  );
  int? _treeIndex;

  void _onTreeTransitionStatus(AnimationStatus status) {
    if (!mounted) return;
    if (status == AnimationStatus.dismissed) {
      setState(() => _treeIndex = null);
    } else if (status == AnimationStatus.completed) {
      // The overview steps out of the layout once it is fully covered.
      setState(() {});
    }
  }

  void _runTreeTransition({required bool open}) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _treeT.value = open ? 1 : 0;
    } else if (open) {
      _treeT.forward();
    } else {
      _treeT.reverse();
    }
  }

  @override
  void initState() {
    super.initState();
    _sheetController.addListener(_onSheetMoved);
    _treeT.addStatusListener(_onTreeTransitionStatus);
    final initialId = widget.initialCategoryId;
    if (initialId != null) {
      final index = widget.families
          .indexWhere((family) => family.categoryId == initialId);
      if (index >= 0 && widget.isolatedTree) {
        // The tree is the screen from the first frame — no fly-in from an
        // overview this visit never shows.
        _sel = index;
        final family = widget.families[index];
        final asked = family.flat.indexWhere(
          (node) => node.exerciseId == widget.initialExerciseId,
        );
        _focus = asked >= 0 ? asked : family.activeFlatIndex;
        _treeIndex = index;
        _treeT.value = 1;
        _reportTreeOpened(index);
      } else if (index >= 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _wheelController.goTo(
            index,
            widget.families[index].activeFlatIndex,
          );
        });
      }
    }
  }

  /// The shell's re-tap signal for the tab this screen is the index page
  /// of. A focused tree counts as "deeper" even though it is not a route,
  /// so a re-tap pulls out to the wheel overview instead of scrolling.
  TabResetNotifier? _tabReset;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tabReset = TabReset.maybeOf(context);
    if (tabReset == _tabReset) return;
    _tabReset?.removeListener(_onTabReset);
    _tabReset = tabReset?..addListener(_onTabReset);
  }

  @override
  void dispose() {
    _tabReset?.removeListener(_onTabReset);
    _sheetController.dispose();
    _treeSheetController.dispose();
    _treeT.dispose();
    _sheetLift.dispose();
    super.dispose();
  }

  void _onSheetMoved() {
    if (!_sheetController.isAttached) return;
    final span = 1 - _sheetRest;
    final lift = span <= 0
        ? 0.0
        : ((_sheetController.size - _sheetRest) / span).clamp(0.0, 1.0);
    _sheetLift.value = lift;
    final open = lift > 0.5;
    if (open != _sheetOpen) setState(() => _sheetOpen = open);
  }

  /// Pulls the Insights sheet over the wheel, or lets it back down to rest.
  /// On the way up, [toActivity] lands on the Activity section instead of
  /// the top.
  Future<void> _moveSheet({required bool up, bool toActivity = false}) async {
    if (!_sheetController.isAttached) return;
    const duration = Duration(milliseconds: 340);
    const curve = Curves.easeOutCubic;

    // Started first: the sheet's controller idles its list when it begins
    // to move, which would stop a scroll already under way.
    final moved = _sheetController.animateTo(
      up ? 1.0 : _sheetRest,
      duration: duration,
      curve: curve,
    );

    // The sheet's own list moves in step with the sheet, so it arrives
    // already where it is going: at Activity when the streak bar opened
    // it, back at the top when it is lowered.
    final activity = _activityKey.currentContext;
    final position =
        activity == null ? null : Scrollable.maybeOf(activity)?.position;
    if (position != null) {
      var target = 0.0;
      if (up && toActivity) {
        final box = activity!.findRenderObject()!;
        // The list can scroll less once the sheet is full height, so the
        // target is held to what will be reachable then.
        final growth =
            _sheetController.sizeToPixels(1.0) - _sheetController.pixels;
        final reachable =
            (position.maxScrollExtent - growth).clamp(0.0, double.infinity);
        target = RenderAbstractViewport.of(box)
            .getOffsetToReveal(box, 0)
            .offset
            .clamp(0.0, reachable);
      }
      if ((position.pixels - target).abs() > 0.5) {
        unawaited(position.animateTo(target, duration: duration, curve: curve));
      }
    }
    await moved;
  }

  /// The re-tap unwinds one layer at a time: a focused tree pulls out to
  /// the overview, and the overview in edit mode ends the edit.
  void _onTabReset() {
    if (_sel != null) {
      _tabReset?.markHandled();
      _treeBack();
    } else if (_editing) {
      _tabReset?.markHandled();
      _finishEditing();
    } else if (_sheetOpen) {
      _tabReset?.markHandled();
      _moveSheet(up: false);
    }
  }

  /// Whether Android's back button has a layer of this screen to undo
  /// before it may leave: a focused tree that pulls out to the wheel, edit
  /// mode, or the Insights sheet pulled over the wheel. A tree whose own
  /// back arrow leaves the screen is left to
  /// the route. Only Android has the button; elsewhere the route's own
  /// back gesture stays as it was.
  bool get _backUnwinds {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    if (_sel != null) {
      return !(widget.exitOnTreeBack && widget.onBack != null);
    }
    return _editing || _sheetOpen;
  }

  /// The back button, one layer at a time, the way the re-tap does it:
  /// the tree's back arrow first, then Done, then the Insights sheet.
  void _onSystemBack() {
    if (_sel != null) {
      _treeBack();
    } else if (_editing) {
      _finishEditing();
    } else if (_sheetOpen) {
      _moveSheet(up: false);
    }
  }

  /// Edit: the same screen, in edit mode — the pill becomes Done, the
  /// panels swap. From a focused tree it edits that tree, right there.
  void _startEditing() {
    if (_editing) return;
    final family = _sel == null ? null : widget.families[_sel!];
    AnalyticsService.capture('skill_trees_edit_opened', properties: {
      'source': widget.source,
      if (family != null) 'skill_tree_id': family.categoryId,
    });
    setState(() => _editing = true);
  }

  /// Done: leave edit mode where the user stands — a host that pushed the
  /// screen as a route leaves the screen instead.
  void _finishEditing() {
    final onDone = widget.onDone;
    if (onDone != null) {
      onDone();
      return;
    }
    setState(() => _editing = false);
  }

  @override
  void didUpdateWidget(covariant SkillWheelScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_sel != null && _sel! >= widget.families.length) {
      _sel = null;
      _focus = 0;
      // The tree it showed is gone: straight back to the overview, once
      // this build is over.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _treeT.value = 0;
      });
    }
    // Switching tabs ends the edit; the focused tree, if any, stays.
    if (oldWidget.isActive && !widget.isActive) _editing = false;
  }

  /// What backing out of a focused tree does — pull out to the wheel, or
  /// leave the screen when the host opened straight into the tree.
  VoidCallback get _treeBack => widget.exitOnTreeBack && widget.onBack != null
      ? widget.onBack!
      : _wheelController.back;

  /// Raises the focused tree's exercise list over the figure, or lets it
  /// back down to rest.
  void _moveTreeSheet({required bool up}) {
    if (!_treeSheetController.isAttached) return;
    // Lowered, the list goes back to its top: scrolling it is what raises
    // the sheet again, and a list left partway down would only scroll.
    final list = _treeListController;
    if (!up && list != null && list.hasClients && list.offset > 0) {
      list.jumpTo(0);
    }
    _treeSheetController.animateTo(
      up ? 1.0 : _treeSheetRest,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  bool get _treeSheetRaised =>
      _treeSheetController.isAttached &&
      _treeSheetController.size > (_treeSheetRest + 1) / 2;

  /// One event each time a tree comes into focus — the wheel overview is
  /// the tab's resting state, so a focused tree is what "explored" means.
  void _reportTreeOpened(int index) {
    if (index < 0 || index >= widget.families.length) return;
    final family = widget.families[index];
    AnalyticsService.capture('skill_tree_opened', properties: {
      'skill_tree_id': family.categoryId,
      'source': widget.source,
      'editing': _editing,
      'is_active': widget.activeCategoryIds.contains(family.categoryId),
      'is_locked': widget.treeLocks.containsKey(family.categoryId),
    });
    // Also a screen view: a focused tree is a page in its own right, it just
    // never goes through a route.
    AnalyticsService.screen('skill_tree_${family.categoryId}', properties: {
      'source': widget.source,
    });
  }

  /// Runs one edit at a time; true when the host saved it.
  Future<bool> _act(Future<bool> Function() action) async {
    if (_acting) return false;
    setState(() => _acting = true);
    try {
      return await action();
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  /// After a saved edit: the toast says what changed, and edit mode ends —
  /// for a host that pushed the screen, by leaving it. The toast is in the
  /// root overlay, so it stays up over whatever the user lands on.
  void _afterEdit(String message) {
    showSkillTreeToast(context, message);
    _finishEditing();
  }

  /// Nodes after [node] along every route through it — the rest of its own
  /// branch, or, for a trunk step, the rest of the trunk plus every branch
  /// (they all pass through it).
  List<WheelNode> _nodesAfter(WheelFamily family, WheelNode node) {
    final trunkIndex =
        family.trunk.indexWhere((step) => step.exerciseId == node.exerciseId);
    if (trunkIndex >= 0) {
      return [
        ...family.trunk.sublist(trunkIndex + 1),
        for (final branch in family.branches) ...branch.steps,
      ];
    }
    for (final branch in family.branches) {
      final index =
          branch.steps.indexWhere((step) => step.exerciseId == node.exerciseId);
      if (index >= 0) return branch.steps.sublist(index + 1);
    }
    return const [];
  }

  /// Whether picking [node] moves the progression backward — the node is
  /// already cleared, or something past it has been reached.
  bool _isBackward(WheelFamily family, WheelNode node) {
    if (node.state.isCleared) return true;
    return _nodesAfter(family, node).any(
      (step) => step.state.isCleared || step.state == WheelNodeState.active,
    );
  }

  /// Confirms stopping the tree's progression, then stops it.
  Future<void> _stopWithConfirm(WheelFamily family, WheelNode node) async {
    final confirmed = await showSkillTreeConfirm(
      context,
      icon: Icons.stop_circle_rounded,
      caution: false,
      title: 'Stop training ${node.name}?',
      body: [
        const TextSpan(text: 'This will remove '),
        skillTreeConfirmBold(node.name),
        const TextSpan(text: ' from your workouts and make '),
        skillTreeConfirmBold('${family.title} progression'),
        const TextSpan(text: ' inactive. Your progress stays saved.'),
      ],
      confirmLabel: 'Stop training',
    );
    if (!confirmed || !mounted) return;
    final saved = await _act(() => widget.onStopTraining!(family));
    if (!saved || !mounted) return;
    _afterEdit('${family.title} paused — progress kept');
  }

  /// Asks the question that fits what picking [node] would do — start,
  /// switch, jump ahead, go back, or unlock a whole tree early — and only
  /// then makes it the trained exercise.
  Future<void> _trainWithConfirm(
    WheelFamily family,
    WheelNode node, {
    required bool familyActive,
    required WheelTreeLock? lock,
  }) async {
    final tree = '${family.title} progression';
    final current =
        familyActive ? family.flat[family.activeFlatIndex].name : null;

    final IconData icon;
    var caution = false;
    final String title;
    final String confirmLabel;
    final List<InlineSpan> body;

    if (lock != null) {
      // 7C — a node inside a tree whose prerequisite is not met.
      icon = Icons.lock_open_rounded;
      caution = true;
      title = 'Start ${node.name} early?';
      confirmLabel = 'Start anyway';
      body = [
        const TextSpan(text: "You haven't completed the prerequisite for "),
        skillTreeConfirmBold(tree),
        const TextSpan(
          text: " yet. Only start this progression if you feel confident "
              "you're ready for ",
        ),
        skillTreeConfirmBold(node.name),
        const TextSpan(text: '.\n\nThis will unlock '),
        skillTreeConfirmBold(tree),
        const TextSpan(text: ' early and add '),
        skillTreeConfirmBold(node.name),
        const TextSpan(text: ' to your workouts.'),
      ];
    } else if (node.state == WheelNodeState.locked) {
      // 7 — a step ahead of the current progression. The earlier steps stay
      // locked until this one is mastered, which then masters them too.
      icon = Icons.move_up;
      caution = true;
      title = 'Start ${node.name}?';
      confirmLabel = 'Start exercise';
      body = [
        const TextSpan(
          text: 'This exercise is ahead of your current progression. Only '
              'continue if you’re confident you can perform it with '
              'good form.\n\nOnce you master it, the earlier exercises in '
              'this path will also be marked as mastered.',
        ),
        if (familyActive) ...[
          const TextSpan(text: '\n\nThis will replace '),
          skillTreeConfirmBold(current!),
          const TextSpan(text: ' in your workouts.'),
        ],
      ];
    } else if (_isBackward(family, node)) {
      if (familyActive) {
        // 8A — an earlier step of a running tree: later steps re-lock.
        icon = Icons.undo_rounded;
        title = 'Go back to ${node.name}?';
        confirmLabel = 'Go back';
        body = [
          const TextSpan(text: 'This will replace '),
          skillTreeConfirmBold(current!),
          const TextSpan(text: ' in your workouts with '),
          skillTreeConfirmBold(node.name),
          const TextSpan(text: '. Exercises after '),
          skillTreeConfirmBold(node.name),
          const TextSpan(
            text: ' will be locked again until you progress through them.',
          ),
        ];
      } else {
        // 8B — a new, earlier starting point in an idle tree.
        icon = Icons.restart_alt_rounded;
        title = 'Start again from ${node.name}?';
        confirmLabel = 'Start exercise';
        body = [
          const TextSpan(text: 'This will add '),
          skillTreeConfirmBold(node.name),
          const TextSpan(text: ' to your workouts and activate '),
          skillTreeConfirmBold(tree),
          const TextSpan(text: '. Exercises after '),
          skillTreeConfirmBold(node.name),
          const TextSpan(
            text: ' will be locked again until you progress through them.',
          ),
        ];
      }
    } else if (familyActive) {
      // 6 — another reachable exercise at the same point: a plain swap.
      icon = Icons.swap_horiz_rounded;
      title = 'Switch to ${node.name}?';
      confirmLabel = 'Switch exercise';
      body = [
        const TextSpan(text: 'This will replace '),
        skillTreeConfirmBold(current!),
        const TextSpan(text: ' in your workouts with '),
        skillTreeConfirmBold(node.name),
        const TextSpan(text: '.'),
      ];
    } else {
      // 5 — start an idle tree at its available step.
      icon = Icons.play_arrow_rounded;
      title = 'Start training ${node.name}?';
      confirmLabel = 'Start training';
      body = [
        const TextSpan(text: 'This will add '),
        skillTreeConfirmBold(node.name),
        const TextSpan(text: ' to your workouts and activate '),
        skillTreeConfirmBold(tree),
        const TextSpan(
          text: ". Once you master it, you'll automatically progress to "
              'the next exercise.',
        ),
      ];
    }

    final confirmed = await showSkillTreeConfirm(
      context,
      icon: icon,
      caution: caution,
      title: title,
      body: body,
      confirmLabel: confirmLabel,
    );
    if (!confirmed || !mounted) return;
    final saved = await _act(() => widget.onTrainNode!(family, node));
    if (!saved || !mounted) return;
    _afterEdit('Now training ${node.name}');
  }

  /// A tap on a step of the focused tree — its row, or its node on the
  /// wheel. The selector moves there; then, viewing, the step's preview
  /// opens and, editing, the step is picked: the one being trained asks to
  /// stop, any other asks to be trained.
  void _pickStep(int flatIndex) {
    final sel = _sel;
    if (sel == null) return;
    final family = widget.families[sel];
    final index = flatIndex.clamp(0, family.flat.length - 1);
    if (index != _focus.clamp(0, family.flat.length - 1)) {
      _wheelController.goTo(sel, index);
    }
    final node = family.flat[index];

    if (!_editing) {
      _openPreview(family, index);
      return;
    }
    if (_acting) return;
    final familyActive = widget.activeCategoryIds.contains(family.categoryId);
    if (node.state == WheelNodeState.active) {
      if (widget.onStopTraining != null) _stopWithConfirm(family, node);
    } else if (widget.onTrainNode != null) {
      _trainWithConfirm(
        family,
        node,
        familyActive: familyActive,
        lock: familyActive ? null : widget.treeLocks[family.categoryId],
      );
    }
  }

  void _openPreview(WheelFamily family, int index) {
    final node = family.flat[index];
    AnalyticsService.capture('skill_tree_step_previewed', properties: {
      'skill_tree_id': family.categoryId,
      'exercise_id': node.exerciseId,
      'node_state': node.state.name,
      'source': widget.source,
    });
    showWheelStepPreview(
      context,
      node: node,
      stats: widget.stepStats[node.exerciseId],
      onOpenExercise: () => widget.onOpenExercise(node),
    );
  }

  /// A focused tree: its figure, with the exercise list in a sheet over
  /// the figure's foot. At rest the sheet shows its first few rows; scrolled
  /// or pulled by its handle it rises to fill the page under the header.
  Widget _focusedTree({
    required WheelFamily family,
    required WheelTreeLock? lock,
    required double bottomInset,
    required double appear,
  }) {
    // The figure comes in over the second half of the way, growing the last
    // little bit into place; the list rises from the bottom the whole way.
    final figureIn =
        const Interval(0.35, 1, curve: Curves.easeOutCubic).transform(appear);
    final sheetIn = Curves.easeOutCubic.transform(appear);
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        // The handle, a group header and a row and a half, above the tab
        // bar the list runs under: enough to say a list is there, and the
        // rest of the page is the figure's. The lock note adds its height.
        final restPx =
            24 + 40 + 56 * 1.5 + bottomInset + (lock == null ? 0 : 68);
        final rest = height <= 0 ? 0.5 : (restPx / height).clamp(0.2, 0.75);
        _treeSheetRest = rest;
        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: height * (1 - rest),
              child: Opacity(
                opacity: figureIn,
                child: Transform.scale(
                  scale: 0.9 + 0.1 * figureIn,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: SkillTreeFigure(
                      key: ValueKey('tree-figure-${family.categoryId}'),
                      family: family,
                      focus: _focus,
                      onNodeTap: _pickStep,
                    ),
                  ),
                ),
              ),
            ),
            Transform.translate(
              offset: Offset(0, (1 - sheetIn) * height * rest),
              child: DraggableScrollableSheet(
                controller: _treeSheetController,
                initialChildSize: rest,
                minChildSize: rest,
                maxChildSize: 1.0,
                snap: true,
                builder: (context, scrollController) {
                  _treeListController = scrollController;
                  return DecoratedBox(
                    decoration: const BoxDecoration(
                      color: AppColors.bg,
                      borderRadius:
                          BorderRadius.vertical(top: Radius.circular(22)),
                      border: Border(top: BorderSide(color: AppColors.divider)),
                      boxShadow: [
                        BoxShadow(
                          color: Color(0x38000000),
                          blurRadius: 28,
                          offset: Offset(0, -10),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _TreeSheetHandle(
                          onTap: () => _moveTreeSheet(up: !_treeSheetRaised),
                          onDrag: (dy) {
                            if (!_treeSheetController.isAttached) return;
                            _treeSheetController.jumpTo(
                              (_treeSheetController.size - dy / height)
                                  .clamp(rest, 1.0),
                            );
                          },
                          onDragEnd: (velocity) => _moveTreeSheet(
                            up: velocity < -200 ||
                                (velocity <= 200 && _treeSheetRaised),
                          ),
                        ),
                        // The lock note is pinned above the list — it must stay
                        // in view while the steps scroll under it.
                        if (lock != null)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(22, 0, 22, 0),
                            child: _TreeLockBanner(lock: lock),
                          ),
                        Expanded(
                          child: WheelExerciseCard(
                            family: family,
                            focus: _focus,
                            bottomInset: bottomInset,
                            stepStats: widget.stepStats,
                            editing: _editing,
                            onPickStep: _pickStep,
                            controller: scrollController,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final family = _sel == null ? null : widget.families[_sel!];
    final bottomInset = MediaQuery.of(context).padding.bottom + 78;
    // Edit mode says so in the title, on the overview and in a tree alike.
    final name = family?.title ?? 'Skill Trees';
    final adding = widget.adding;
    final isolated = widget.isolatedTree && family != null;
    final title = adding
        ? 'Add $name'
        : _editing
            ? 'Edit $name'
            : name;
    final hint = family == null
        ? 'Select the skill tree you wish to edit'
        : 'Choose the exercise you want to train.';

    return PopScope(
      canPop: !_backUnwinds,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onSystemBack();
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Where the performance sheet rests: just under the wheel band. The
          // header height mirrors the compact header row below; the band
          // height is the wheel's overview framing scaled to width.
          const headerHeight = 54.0;
          final bandHeight =
              SkillWheel.overviewBandHeight * constraints.maxWidth / 400;
          final minFraction =
              (1 - (headerHeight + bandHeight) / constraints.maxHeight)
                  .clamp(0.15, 0.9);
          _sheetRest = minFraction;

          return Stack(
            fit: StackFit.expand,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Compact header: one row pinned at the very top, so the
                  // wheel below gets the vertical room. The focused view takes
                  // extra breathing room under the title.
                  Padding(
                    // With a back arrow the row starts 12pt earlier: the
                    // arrow's 44pt box centres its glyph where the bare 22pt
                    // glyph used to sit, and the title keeps its old left edge.
                    padding: EdgeInsets.fromLTRB(
                      _sel != null || widget.onBack != null ? 10 : 22,
                      7,
                      22,
                      _sel == null ? 3 : 15,
                    ),
                    child: SizedBox(
                      // Tall enough for the 30px title's full line box and for
                      // the 44pt hit areas of the icons beside it.
                      height: 44,
                      child: Row(
                        children: [
                          if (_sel != null)
                            _HeaderIconButton(
                              icon: Icons.arrow_back_ios_new_rounded,
                              semanticLabel: 'Back',
                              onTap: _treeBack,
                            )
                          else if (widget.onBack != null)
                            _HeaderIconButton(
                              icon: Icons.arrow_back_ios_new_rounded,
                              semanticLabel: 'Back',
                              onTap: widget.onBack,
                            ),
                          Expanded(
                            // A title too long for the row — "Edit Handstand
                            // Pushups" — scales down to fit rather than
                            // losing its end to an ellipsis.
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  title,
                                  maxLines: 1,
                                  style: const TextStyle(
                                    fontSize: 30,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.9,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (widget.editable && !adding) ...[
                            const SizedBox(width: 12),
                            _EditPill(
                              editing: _editing,
                              onTap: _editing ? _finishEditing : _startEditing,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  // Editing: the hint strip under the title says what a tap
                  // does now — pick a tree on the overview, a step in a
                  // focused tree. It unfolds with the mode and folds away
                  // with it.
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOut,
                    switchOutCurve: Curves.easeIn,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SizeTransition(
                        sizeFactor: animation,
                        axisAlignment: -1,
                        child: child,
                      ),
                    ),
                    child: _editing
                        ? _EditHint(
                            key: ValueKey(hint),
                            message: hint,
                          )
                        : const SizedBox.shrink(key: ValueKey('no-hint')),
                  ),
                  Expanded(
                    child: AnimatedBuilder(
                      animation: _treeT,
                      builder: (context, overview) {
                        final t = _treeT.value;
                        final index = _treeIndex;
                        final shown =
                            index != null && index < widget.families.length
                                ? widget.families[index]
                                : null;
                        final shownActive = shown != null &&
                            widget.activeCategoryIds.contains(shown.categoryId);
                        return Stack(
                          fit: StackFit.expand,
                          children: [
                            // The overview: the wheel and the panel under
                            // it. It fades over the first half of the way
                            // to a tree, and once covered steps out of the
                            // layout — kept alive, because the wheel still
                            // holds which tree and step are in focus.
                            Visibility(
                              visible: t < 1,
                              maintainState: true,
                              child: IgnorePointer(
                                ignoring: family != null,
                                child: Opacity(
                                  opacity: 1 -
                                      const Interval(0, 0.6,
                                              curve: Curves.easeOut)
                                          .transform(t),
                                  child: overview,
                                ),
                              ),
                            ),
                            if (shown != null && t > 0)
                              IgnorePointer(
                                ignoring: family == null,
                                child: _focusedTree(
                                  family: shown,
                                  lock: shownActive
                                      ? null
                                      : widget.treeLocks[shown.categoryId],
                                  bottomInset: bottomInset,
                                  appear: t,
                                ),
                              ),
                          ],
                        );
                      },
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Natural height where there is room, shrunk to
                          // fit where there is not — the panel below always
                          // keeps a share.
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxHeight: constraints.maxHeight * 0.62,
                            ),
                            child: SkillWheel(
                              families: widget.families,
                              controller: _wheelController,
                              activeCategoryIds: widget.activeCategoryIds,
                              lockedCategoryIds: widget.treeLocks.keys.toSet(),
                              initialSelected: isolated ? _sel : null,
                              initialFocus: isolated ? _focus : 0,
                              hideUnfocused: isolated,
                              lockFamily: isolated,
                              onChanged: (sel, focus) {
                                final opens = sel != null && _sel == null;
                                final closes = sel == null && _sel != null;
                                setState(() {
                                  if (sel != null && sel != _sel) {
                                    _reportTreeOpened(sel);
                                  }
                                  _sel = sel;
                                  _focus = focus;
                                  if (sel != null) _treeIndex = sel;
                                });
                                if (opens || closes) {
                                  _runTreeTransition(open: opens);
                                }
                              },
                              // A node tapped on the focused tree is a step tapped.
                              onNodeTap: _pickStep,
                            ),
                          ),
                          Expanded(
                              child:
                                  // Edit and Done cross-fade the overview's
                                  // panel: the list of progressions in, the
                                  // performance sheet (below, in the stack)
                                  // sliding away.
                                  AnimatedSwitcher(
                            duration: const Duration(milliseconds: 260),
                            child: _editing
                                ? _ProgressionsPanel(
                                    key: const ValueKey('progressions'),
                                    families: widget.families,
                                    activeCategoryIds: widget.activeCategoryIds,
                                    treeLocks: widget.treeLocks,
                                    bottomInset: bottomInset,
                                    onOpenFamily: (index) =>
                                        _wheelController.goTo(
                                      index,
                                      widget.families[index].activeFlatIndex,
                                    ),
                                  )
                                : widget.performance == null
                                    // Viewing with nothing else under the
                                    // wheel: the same guidance the editing
                                    // overview gives, in one line.
                                    ? _ReadOnlyOverviewNote(
                                        key: const ValueKey('note'),
                                        hasEdit: widget.editable,
                                      )
                                    : const SizedBox.shrink(
                                        key: ValueKey('sheet-room'),
                                      ),
                          )),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              // The system-style back swipe: a rightward drag starting at the
              // screen's left edge pulls out of the focused tree. Taps pass
              // through, so the back arrow underneath keeps working.
              if (family != null)
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: 28,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onHorizontalDragStart: (_) => _edgeDragDx = 0,
                    onHorizontalDragUpdate: (d) => _edgeDragDx += d.delta.dx,
                    onHorizontalDragEnd: (_) {
                      if (_edgeDragDx > 50) _treeBack();
                    },
                  ),
                ),
              // Insights rides in a sheet: resting just under the wheel,
              // draggable up to snap over it at the top of the page, and back
              // down to the resting view. Edit slides it off the bottom and
              // Done brings it back; while it is away it takes no touches.
              if ((family == null || _treeT.isAnimating) &&
                  widget.performance != null)
                IgnorePointer(
                  ignoring: _editing || family != null,
                  child: FadeTransition(
                    opacity: ReverseAnimation(
                      CurvedAnimation(
                        parent: _treeT,
                        curve: const Interval(0, 0.6, curve: Curves.easeOut),
                      ),
                    ),
                    child: AnimatedSlide(
                      offset: _editing ? const Offset(0, 1) : Offset.zero,
                      duration: const Duration(milliseconds: 320),
                      curve: Curves.easeOutCubic,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          DraggableScrollableSheet(
                            controller: _sheetController,
                            initialChildSize: minFraction,
                            minChildSize: minFraction,
                            maxChildSize: 1.0,
                            snap: true,
                            builder: (context, scrollController) =>
                                DecoratedBox(
                              decoration: const BoxDecoration(
                                color: AppColors.bg,
                                border: Border(
                                  top: BorderSide(color: AppColors.divider),
                                ),
                              ),
                              child: InsightsPanel(
                                overview: widget.performance!,
                                workouts: widget.workouts,
                                femaleFigure: widget.femaleFigure,
                                now: widget.now ?? _openedAt,
                                controller: scrollController,
                                bottomInset: bottomInset,
                                expanded: _sheetOpen,
                                onToggle: () => _moveSheet(up: !_sheetOpen),
                                activityKey: _activityKey,
                              ),
                            ),
                          ),
                          // At rest the sheet shows trends only, so a bar
                          // above the tab bar says what else is in it. It
                          // fades out as the sheet rises.
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: MediaQuery.of(context).padding.bottom,
                            child: ValueListenableBuilder<double>(
                              valueListenable: _sheetLift,
                              builder: (context, lift, child) {
                                final opacity = (1 - lift * 4).clamp(0.0, 1.0);
                                return IgnorePointer(
                                  ignoring: opacity < 0.5,
                                  child:
                                      Opacity(opacity: opacity, child: child),
                                );
                              },
                              child: InsightsStreakBar(
                                workouts: widget.workouts,
                                now: widget.now ?? _openedAt,
                                onTap: () =>
                                    _moveSheet(up: true, toActivity: true),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// The grab handle at the top of a focused tree's exercise sheet. A tap
/// raises or lowers the sheet, and a drag on it moves the sheet directly —
/// the list under it does the same by being scrolled.
class _TreeSheetHandle extends StatelessWidget {
  final VoidCallback onTap;
  final void Function(double dy) onDrag;
  final void Function(double velocity) onDragEnd;

  const _TreeSheetHandle({
    required this.onTap,
    required this.onDrag,
    required this.onDragEnd,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Exercise list',
      hint: 'Expands or collapses the list',
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onVerticalDragUpdate: (details) => onDrag(details.primaryDelta ?? 0),
        onVerticalDragEnd: (details) => onDragEnd(details.primaryVelocity ?? 0),
        child: SizedBox(
          height: 24,
          child: Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0x29FFFFFF),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Edit mode's hint under the title: what a tap does now.
class _EditHint extends StatelessWidget {
  final String message;

  const _EditHint({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: AppColors.accentBright.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: AppColors.accentBright.withValues(alpha: 0.40),
          ),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.touch_app_rounded,
              size: 20,
              color: AppColors.accentBright,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  height: 1.3,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The header's mode pill: a soft gray Edit beside the title, which fills
/// blue and reads Done for as long as edit mode is on.
class _EditPill extends StatelessWidget {
  final bool editing;
  final VoidCallback onTap;

  const _EditPill({required this.editing, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      semanticLabel: editing ? 'Done editing' : 'Edit skill trees',
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: editing
              ? AppColors.accentPrimary
              : Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(
            color: editing
                ? AppColors.accentPrimary
                : Colors.white.withValues(alpha: 0.06),
          ),
        ),
        child: Text(
          editing ? 'Done' : 'Edit',
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.15,
            color: AppColors.textPrimary,
          ),
        ),
      ),
    );
  }
}

/// A header icon with a full 44pt hit area around a 22–28pt glyph.
class _HeaderIconButton extends StatelessWidget {
  final IconData icon;
  final String semanticLabel;
  final VoidCallback? onTap;

  const _HeaderIconButton({
    required this.icon,
    required this.semanticLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      semanticLabel: semanticLabel,
      child: SizedBox(
        width: 44,
        height: 44,
        child: Icon(icon, size: 22, color: AppColors.textSecondary),
      ),
    );
  }
}

/// The amber note under the wheel while a locked tree is focused: what
/// unlocks it.
class _TreeLockBanner extends StatelessWidget {
  final WheelTreeLock lock;

  const _TreeLockBanner({required this.lock});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(
              Icons.lock_rounded,
              size: 14,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  const TextSpan(
                    text: 'Locked tree. ',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const TextSpan(text: 'Unlocks when you master '),
                  TextSpan(
                    text: lock.prereqExerciseName,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  TextSpan(text: ' in the ${lock.prereqTreeTitle} tree.'),
                ],
              ),
              style: const TextStyle(
                fontSize: 12,
                height: 1.5,
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Under the read-only wheel when no performance sheet takes the space:
/// what the wheel is for and where a progression gets started.
class _ReadOnlyOverviewNote extends StatelessWidget {
  /// Whether the header carries the Edit pill — the note then points there
  /// rather than at the Program tab.
  final bool hasEdit;

  const _ReadOnlyOverviewNote({super.key, required this.hasEdit});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.divider)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 14, 22, 0),
        child: Text(
          hasEdit
              ? 'Tap a tree to see its steps. Edit starts or changes a '
                  'progression.'
              : 'Tap a tree to see its steps. Start or change a progression '
                  'from the Program tab.',
          style: const TextStyle(
            fontSize: 13.5,
            height: 1.55,
            color: AppColors.textMuted,
          ),
        ),
      ),
    );
  }
}

/// The overview panel of the editable wheel: every tree, running ones
/// first, one row each — a status dot, the tree's name, and a status line
/// that says what it is doing ("Training · Pistol Squat", "Not training",
/// "Locked"). A tap flies into the tree.
class _ProgressionsPanel extends StatelessWidget {
  final List<WheelFamily> families;
  final Set<String> activeCategoryIds;
  final Map<String, WheelTreeLock> treeLocks;
  final double bottomInset;
  final void Function(int familyIndex) onOpenFamily;

  const _ProgressionsPanel({
    super.key,
    required this.families,
    required this.activeCategoryIds,
    required this.treeLocks,
    required this.bottomInset,
    required this.onOpenFamily,
  });

  Widget _sectionLabel(String label, {required double top}) {
    return Padding(
      padding: EdgeInsets.only(top: top, bottom: 2),
      child: Text(
        label,
        style: const TextStyle(
          fontFamily: 'RobotoMono',
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.37,
          color: AppColors.textMuted,
        ),
      ),
    );
  }

  Widget _treeRow(
    int index,
    WheelFamily family, {
    required bool active,
    required bool last,
  }) {
    final locked = !active && treeLocks.containsKey(family.categoryId);

    // The wheel's blue dot while running, a hollow white ring for a tree
    // that could start, the padlock behind an unmet prerequisite.
    final Widget marker;
    final String status;
    if (active) {
      marker = Container(
        width: 9,
        height: 9,
        decoration: const BoxDecoration(
          color: AppColors.accentBright,
          shape: BoxShape.circle,
        ),
      );
      status = 'Training · ${family.flat[family.activeFlatIndex].name}';
    } else if (locked) {
      marker = const Icon(
        Icons.lock_rounded,
        size: 14,
        color: Color(0xFF4A4B52),
      );
      status = 'Locked';
    } else {
      marker = Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.textPrimary, width: 1.5),
        ),
      );
      status = 'Not training';
    }

    return Pressable(
      onTap: () => onOpenFamily(index),
      child: Opacity(
        opacity: locked ? 0.7 : 1,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            border: last
                ? null
                : const Border(bottom: BorderSide(color: AppColors.divider)),
          ),
          child: Row(
            children: [
              SizedBox(width: 18, child: Center(child: marker)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      family.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                        letterSpacing: -0.16,
                        height: 1.25,
                        color: locked
                            ? AppColors.textMuted
                            : AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      status,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.25,
                        color: active
                            ? AppColors.accentBright
                            : AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              const Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: Color(0xFF66676E),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final running = <(int, WheelFamily)>[];
    final idle = <(int, WheelFamily)>[];
    for (var i = 0; i < families.length; i++) {
      final family = families[i];
      (activeCategoryIds.contains(family.categoryId) ? running : idle)
          .add((i, family));
    }

    List<Widget> inactive({required double top}) => [
          _sectionLabel('INACTIVE SKILL TREES', top: top),
          for (final (i, (index, family)) in idle.indexed)
            _treeRow(
              index,
              family,
              active: false,
              last: i == idle.length - 1,
            ),
        ];

    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.divider)),
      ),
      child: ListView(
        padding: EdgeInsets.fromLTRB(22, 6, 22, bottomInset),
        children: [
          _sectionLabel('ACTIVE SKILL TREES', top: 12),
          if (running.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Text(
                'No progression is running yet. Tap a tree below, pick an '
                'exercise, and start there — your workouts follow.',
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.55,
                  color: AppColors.textMuted,
                ),
              ),
            )
          else
            for (final (i, (index, family)) in running.indexed)
              _treeRow(
                index,
                family,
                active: true,
                last: i == running.length - 1,
              ),
          if (idle.isNotEmpty) ...inactive(top: 20),
        ],
      ),
    );
  }
}
