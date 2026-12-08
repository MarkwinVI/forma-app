import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/polished.dart';
import '../../data/catalog/exercise_catalog.dart';
import '../../data/models/exercise_model.dart';
import '../../data/models/training_program_model.dart';
import 'program_balance.dart';
import 'program_day_items.dart';

/// The movement an item counts toward: its catalog exercise's, or what the
/// item itself reports for one the catalog does not hold.
ExerciseCategory balanceCategoryFor(ProgramDayItem item) =>
    (item.exerciseId == null
            ? null
            : ExerciseCatalog.findById(item.exerciseId!))
        ?.category ??
    item.category;

/// The program's workouts as the balance count reads them. An item's
/// movement is its catalog exercise's; one the catalog does not hold falls
/// back to what the item itself reports.
BalanceWorkoutInput balanceWorkoutFor(
  TrainingSessionType sessionType,
  List<ProgramDayItem> items,
) {
  return BalanceWorkoutInput(
    sessionType: sessionType,
    exercises: [
      for (final item in items)
        BalanceExerciseInput(
          name: item.name,
          category: balanceCategoryFor(item),
          source: item.kind == ProgramDayItemKind.progression
              ? BalanceExerciseSource.skillTree
              : BalanceExerciseSource.accessory,
        ),
    ],
  );
}

/// What a movement is, in one line.
String programBalanceMovementDescription(ExerciseCategory category) {
  switch (category) {
    case ExerciseCategory.horizontalPush:
      return 'Pushing away from your chest, like push-ups.';
    case ExerciseCategory.verticalPush:
      return 'Pushing overhead or straight down, like handstand push-ups '
          'and dips.';
    case ExerciseCategory.horizontalPull:
      return 'Pulling toward your chest, like rows.';
    case ExerciseCategory.verticalPull:
      return 'Pulling from overhead, like pull-ups.';
    case ExerciseCategory.squat:
      return 'Bending at the knees, like squats and lunges.';
    case ExerciseCategory.hinge:
      return 'Bending at the hips, like bridges and deadlifts.';
    case ExerciseCategory.core:
      return 'Holding your trunk rigid, like L-sits and planks.';
    case ExerciseCategory.skill:
    case ExerciseCategory.other:
      return '';
  }
}

String _countLabel(int minPerWeek, int maxPerWeek) =>
    '${formatBalanceRange(minPerWeek, maxPerWeek)}×';

String _spokenCount(int minPerWeek, int maxPerWeek) {
  if (minPerWeek != maxPerWeek) {
    return '$minPerWeek to $maxPerWeek times a week';
  }
  return minPerWeek == 1 ? '1 time a week' : '$minPerWeek times a week';
}

/// The verdict on a movement, as its row says it.
String programBalanceStatusLabel(MovementBalanceStatus status) {
  switch (status) {
    case MovementBalanceStatus.tooLittle:
      return 'Too little';
    case MovementBalanceStatus.inRange:
      return 'OK';
    case MovementBalanceStatus.tooMuch:
      return 'Too much';
  }
}

/// The Program tab's way into the balance page: a fixed title and the
/// verdict in one word.
class ProgramBalanceRow extends StatelessWidget {
  final bool balanced;
  final VoidCallback onTap;

  const ProgramBalanceRow({
    super.key,
    required this.balanced,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final verdict = balanced ? 'Balanced' : 'Unbalanced';
    return Pressable(
      onTap: onTap,
      semanticLabel: 'Program balance, $verdict',
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
        decoration: BoxDecoration(
          border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Program balance',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                      letterSpacing: -0.16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: balanced ? AppColors.green : AppColors.amber,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          verdict,
                          style: const TextStyle(
                            fontSize: 13.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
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
    );
  }
}

/// A skill tree the program could start to train a movement.
class BalanceTreeOffer {
  final String skillCategoryId;
  final String branchId;

  /// The tree's name — "Rows".
  final String title;

  /// The exercise it would open on.
  final String startsAt;

  /// The workouts it would join, as one phrase — "Pull day".
  final String workouts;

  /// The fewest and the most times a week those workouts come up.
  final int minPerWeek;
  final int maxPerWeek;

  const BalanceTreeOffer({
    required this.skillCategoryId,
    required this.branchId,
    required this.title,
    required this.startsAt,
    required this.workouts,
    required this.minPerWeek,
    required this.maxPerWeek,
  });
}

/// What an action did to the program: the line that says so, and how to
/// take it back.
class BalanceChange {
  final String message;
  final Future<void> Function()? undo;

  const BalanceChange({required this.message, this.undo});
}

/// What the balance page can do to the program. The page only asks; the
/// Program tab, which owns the program, does the writing.
class ProgramBalanceActions {
  /// The balance as the program stands now, re-read after every action.
  final ProgramBalance Function() read;

  /// The tree that would train a movement, or null when every tree for it
  /// is already running or still locked.
  final BalanceTreeOffer? Function(ExerciseCategory category) treeOffer;
  final Future<BalanceChange?> Function(BalanceTreeOffer offer) addTree;

  /// Opens the exercise picker on a movement. Null when nothing was picked.
  final Future<BalanceChange?> Function(ExerciseCategory category) addAccessory;
  final Future<BalanceChange?> Function(
    ExerciseCategory category,
    BalanceExercise exercise,
  ) removeExercise;

  /// Open the split and frequency sheets with the suggestion already
  /// picked; saving is still the user's tap.
  final Future<void> Function(TrainingProgramType split) changeSplit;
  final Future<void> Function(int daysPerWeek) changeFrequency;

  const ProgramBalanceActions({
    required this.read,
    required this.treeOffer,
    required this.addTree,
    required this.addAccessory,
    required this.removeExercise,
    required this.changeSplit,
    required this.changeFrequency,
  });
}

/// Every movement's week: how often it is trained and by what, and — given
/// [actions] — the changes that would bring it into range.
class ProgramBalanceView extends StatefulWidget {
  /// The balance the page opens on.
  final ProgramBalance balance;

  /// Null leaves the page read-only.
  final ProgramBalanceActions? actions;

  const ProgramBalanceView({super.key, required this.balance, this.actions});

  @override
  State<ProgramBalanceView> createState() => _ProgramBalanceViewState();
}

class _ProgramBalanceViewState extends State<ProgramBalanceView> {
  /// The rows unfolded. None to begin with: the page opens on the seven
  /// verdicts, and the detail is one tap away.
  final Set<ExerciseCategory> _open = {};

  late ProgramBalance _balance = widget.balance;

  /// One action at a time: a second tap while the first is still writing
  /// would be read against a program that is about to change.
  bool _busy = false;

  /// Runs an action, re-reads the balance, and says what happened.
  Future<void> _run(Future<BalanceChange?> Function() action) async {
    final actions = widget.actions;
    if (actions == null || _busy) return;
    setState(() => _busy = true);
    BalanceChange? change;
    try {
      change = await action();
    } catch (error, stackTrace) {
      debugPrint('Program balance action failed: $error\n$stackTrace');
      change = const BalanceChange(
        message: "Couldn't save that. Check your connection and try again.",
      );
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _balance = actions.read();
    });
    if (change == null) return;
    final undo = change.undo;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(change.message),
          action: undo == null
              ? null
              : SnackBarAction(
                  label: 'Undo',
                  onPressed: () => _run(() async {
                    await undo();
                    return null;
                  }),
                ),
        ),
      );
  }

  Future<void> _addTree(BalanceTreeOffer offer) async {
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (_) => _AddTreeSheet(offer: offer),
    );
    if (confirmed != true || !mounted) return;
    await _run(() => widget.actions!.addTree(offer));
  }

  List<_ActionLink> _linksFor(MovementBalance movement) {
    final actions = widget.actions;
    if (actions == null) return const [];
    switch (movement.status) {
      case MovementBalanceStatus.inRange:
        return const [];
      case MovementBalanceStatus.tooLittle:
        final offer = actions.treeOffer(movement.category);
        return [
          if (offer != null)
            _ActionLink(
              label: 'Add ${offer.title} skill tree',
              onTap: () => _addTree(offer),
            ),
          _ActionLink(
            label: 'Add an accessory',
            onTap: () => _run(() => actions.addAccessory(movement.category)),
          ),
        ];
      case MovementBalanceStatus.tooMuch:
        return [
          for (final exercise in movement.exercises)
            _ActionLink(
              label: 'Remove ${exercise.name}',
              destructive: true,
              onTap: () => _run(
                () => actions.removeExercise(movement.category, exercise),
              ),
            ),
        ];
    }
  }

  List<_ActionLink> _suggestionLinks() {
    final actions = widget.actions;
    final suggestion = _balance.suggestion;
    if (actions == null || suggestion == null) return const [];
    // The sentence above names the split and the days; the links only say
    // which setting to open, on the first of each already picked.
    return [
      if (suggestion.splits.isNotEmpty)
        _ActionLink(
          label: 'Update split',
          onTap: () => _run(() async {
            await actions.changeSplit(suggestion.splits.first);
            return null;
          }),
        ),
      if (suggestion.frequencies.isNotEmpty)
        _ActionLink(
          label: 'Update frequency',
          onTap: () => _run(() async {
            await actions.changeFrequency(suggestion.frequencies.first);
            return null;
          }),
        ),
    ];
  }

  void _toggle(ExerciseCategory category) {
    setState(() {
      if (!_open.remove(category)) _open.add(category);
    });
  }

  @override
  Widget build(BuildContext context) {
    final balance = _balance;
    final suggestion = programBalanceSuggestionSentence(balance);
    final suggestionLinks = _suggestionLinks();
    final movements = balance.movementsOffFirst;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            22,
            5,
            22,
            MediaQuery.of(context).padding.bottom + 32,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Pressable(
                semanticLabel: 'Back',
                onTap: () => Navigator.of(context).pop(),
                child: const Padding(
                  // 44pt hit area around a 26pt glyph.
                  padding: EdgeInsets.only(right: 18, bottom: 9, top: 9),
                  child: Icon(
                    Icons.chevron_left_rounded,
                    size: 26,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              const SizedBox(height: 1),
              const Text(
                'Program balance',
                style: TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                  letterSpacing: -1.02,
                  height: 1.05,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Aim for each movement 2 to 5 times a week.',
                style: TextStyle(
                  fontSize: 15,
                  color: AppColors.textSecondary,
                  height: 1.45,
                ),
              ),
              if (suggestion != null)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: 18),
                  padding: EdgeInsets.fromLTRB(
                    16,
                    16,
                    16,
                    // The links bring their own 44pt of height.
                    suggestionLinks.isEmpty ? 16 : 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        suggestion,
                        style: const TextStyle(
                          fontSize: 15,
                          color: AppColors.textPrimary,
                          height: 1.45,
                        ),
                      ),
                      if (suggestionLinks.isNotEmpty) const SizedBox(height: 4),
                      for (final link in suggestionLinks)
                        _ActionLinkRow(link: link, enabled: !_busy),
                    ],
                  ),
                ),
              const Padding(
                padding: EdgeInsets.only(top: 28, bottom: 6),
                // A Wrap, so the unit drops under the label rather than
                // overflowing when the text is set very large.
                child: SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.end,
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      Text(
                        'MOVEMENTS',
                        style: TextStyle(
                          fontFamily: 'RobotoMono',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textMuted,
                          letterSpacing: 1.65,
                        ),
                      ),
                      Text(
                        'frequency',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              for (var i = 0; i < movements.length; i++)
                _MovementRow(
                  movement: movements[i],
                  // One workout needs no naming.
                  showWorkouts:
                      balance.programType != TrainingProgramType.fullBody,
                  open: _open.contains(movements[i].category),
                  last: i == movements.length - 1,
                  links: _linksFor(movements[i]),
                  linksEnabled: !_busy,
                  onTap: () => _toggle(movements[i].category),
                ),
              // Only a split has weeks that differ.
              if (balance.programType != TrainingProgramType.fullBody)
                const Padding(
                  padding: EdgeInsets.only(top: 18),
                  child: Text(
                    'On a split routine the days take turns, so some weeks '
                    'have one more than others.',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textMuted,
                      height: 1.45,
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

/// The space the row's chevron takes, kept clear beside each exercise so
/// its count sits under the row's.
const double _chevronSlot = 26;

class _MovementRow extends StatelessWidget {
  final MovementBalance movement;
  final bool showWorkouts;
  final bool open;
  final bool last;
  final List<_ActionLink> links;
  final bool linksEnabled;
  final VoidCallback onTap;

  const _MovementRow({
    required this.movement,
    required this.showWorkouts,
    required this.open,
    required this.last,
    required this.links,
    required this.linksEnabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final name = programPatternLabel(movement.category);
    final verdict = programBalanceStatusLabel(movement.status);
    return Container(
      decoration: BoxDecoration(
        border: last
            ? null
            : const Border(bottom: BorderSide(color: AppColors.divider)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            expanded: open,
            child: Pressable(
              onTap: onTap,
              semanticLabel: '$name, $verdict',
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 52),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Text(
                          name,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Flexible(
                        flex: 2,
                        child: Text(
                          verdict,
                          textAlign: TextAlign.end,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: movement.isOff
                                ? AppColors.amber
                                : AppColors.textPrimary,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: _chevronSlot,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: Icon(
                            open
                                ? Icons.keyboard_arrow_up_rounded
                                : Icons.keyboard_arrow_down_rounded,
                            size: 20,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (open)
            Padding(
              // The links bring their own 44pt of height.
              padding: EdgeInsets.only(bottom: links.isEmpty ? 14 : 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    programBalanceMovementDescription(movement.category),
                    style: const TextStyle(
                      fontSize: 14,
                      color: AppColors.textMuted,
                      height: 1.45,
                    ),
                  ),
                  if (movement.exercises.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 10),
                      child: Text(
                        'Nothing in your week trains this.',
                        style: TextStyle(
                          fontSize: 15,
                          color: AppColors.textPrimary,
                          height: 1.45,
                        ),
                      ),
                    )
                  else ...[
                    for (final exercise in movement.exercises)
                      _ExerciseLine(
                        exercise: exercise,
                        showWorkouts: showWorkouts,
                      ),
                    _TotalLine(movement: movement),
                  ],
                  if (links.isNotEmpty) const SizedBox(height: 6),
                  for (final link in links)
                    _ActionLinkRow(link: link, enabled: linksEnabled),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ExerciseLine extends StatelessWidget {
  final BalanceExercise exercise;
  final bool showWorkouts;

  const _ExerciseLine({required this.exercise, required this.showWorkouts});

  @override
  Widget build(BuildContext context) {
    final source = exercise.source == BalanceExerciseSource.skillTree
        ? 'Skill tree'
        : 'Accessory';
    final workouts = [
      if (showWorkouts)
        for (final type in exercise.sessionTypes) programWorkoutDayName(type),
    ];
    final tag = [source, ...workouts].join(' · ');
    final spoken = _spokenCount(exercise.minPerWeek, exercise.maxPerWeek);
    return Semantics(
      label: '${[exercise.name, source, ...workouts].join(', ')}, $spoken',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(top: 10, right: _chevronSlot),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              // The tag follows the name on its line, and drops under it
              // when the two no longer fit side by side.
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 2,
                children: [
                  Text(
                    exercise.name,
                    style: const TextStyle(
                      fontSize: 15,
                      color: AppColors.textSecondary,
                      height: 1.3,
                    ),
                  ),
                  Text(
                    tag,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text(
              _countLabel(exercise.minPerWeek, exercise.maxPerWeek),
              style: const TextStyle(
                fontSize: 15,
                color: AppColors.textSecondary,
                height: 1.3,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What the exercises above it add up to — the number the verdict is on.
class _TotalLine extends StatelessWidget {
  final MovementBalance movement;

  const _TotalLine({required this.movement});

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w600,
      color: movement.isOff ? AppColors.amber : AppColors.textPrimary,
      height: 1.3,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Semantics(
      label: 'Total, '
          '${_spokenCount(movement.minPerWeek, movement.maxPerWeek)}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(top: 10, right: _chevronSlot),
        child: Row(
          children: [
            Expanded(child: Text('Total', style: style)),
            const SizedBox(width: 10),
            Text(
              _countLabel(movement.minPerWeek, movement.maxPerWeek),
              style: style,
            ),
          ],
        ),
      ),
    );
  }
}

/// One thing a row or the suggestion offers to do.
class _ActionLink {
  final String label;
  final bool destructive;
  final VoidCallback onTap;

  const _ActionLink({
    required this.label,
    required this.onTap,
    this.destructive = false,
  });
}

/// A text link on a line of its own, 44pt tall.
class _ActionLinkRow extends StatelessWidget {
  final _ActionLink link;
  final bool enabled;

  const _ActionLinkRow({required this.link, required this.enabled});

  @override
  Widget build(BuildContext context) {
    final color = link.destructive ? AppColors.red : AppColors.accentPrimary;
    return Align(
      alignment: Alignment.centerLeft,
      child: Pressable(
        onTap: enabled ? link.onTap : null,
        semanticLabel: link.label,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Align(
            alignment: Alignment.centerLeft,
            widthFactor: 1,
            child: Text(
              link.label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: enabled ? color : color.withValues(alpha: 0.5),
                height: 1.3,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What adding a skill tree does, before it is done: where the tree starts,
/// which workout it joins and how often that comes up.
class _AddTreeSheet extends StatelessWidget {
  final BalanceTreeOffer offer;

  const _AddTreeSheet({required this.offer});

  @override
  Widget build(BuildContext context) {
    final facts = [
      ('Starts at', offer.startsAt),
      ('Goes on', offer.workouts),
      ('Comes up', '${_countLabel(offer.minPerWeek, offer.maxPerWeek)} a week'),
    ];
    return SheetShell(
      title: 'Add ${offer.title} skill tree',
      sub: 'A skill tree progresses on its own as you get stronger.',
      footer: PillButton(
        label: 'Add to ${offer.workouts}',
        onTap: () => Navigator.of(context).pop(true),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < facts.length; i++)
              Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  border: i == facts.length - 1
                      ? null
                      : const Border(
                          bottom: BorderSide(color: AppColors.divider),
                        ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      facts[i].$1,
                      style: const TextStyle(
                        fontSize: 15,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        facts[i].$2,
                        textAlign: TextAlign.end,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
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
