import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/loading_indicator.dart';
import '../../core/widgets/polished.dart';
import '../../data/services/analytics_service.dart';
import '../../data/services/auth_service.dart';
import '../progress/skill_wheel_bundle.dart';
import '../progress/widgets/skill_wheel.dart';
import 'program_skill_wheel_view.dart';

/// Add exercise → Skill tree progression: the skill trees the user is not
/// training, as a plain list. Picking one opens that tree on its own, where
/// the exercise to start with is chosen; the choice comes back to the
/// workout as a [SkillWheelPick].
///
/// Trees already being trained are not listed. Adding is for starting a
/// tree — moving or stopping a running one is Edit progression's job, on
/// the tree's row in the workout.
class AddProgressionView extends StatefulWidget {
  const AddProgressionView({super.key});

  @override
  State<AddProgressionView> createState() => _AddProgressionViewState();
}

class _AddProgressionViewState extends State<AddProgressionView> {
  bool _loading = true;
  bool _loadFailed = false;
  SkillWheelBundle? _bundle;

  @override
  void initState() {
    super.initState();
    AnalyticsService.screen('add_progression');
    _load();
  }

  Future<void> _load() async {
    final userId = AuthService().currentUser?.id;
    if (userId == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final bundle = await loadSkillWheelBundle(userId);
      if (!mounted) return;
      setState(() {
        _bundle = bundle;
        _loading = false;
        _loadFailed = false;
      });
    } catch (error, stackTrace) {
      debugPrint('Failed to load skill trees: $error\n$stackTrace');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  Future<void> _retry() async {
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    await _load();
  }

  /// The tree, alone, to pick its exercise in. A pick ends this view too:
  /// the workout is where the user was headed.
  Future<void> _openTree(WheelFamily family) async {
    final pick = await Navigator.of(context).push<SkillWheelPick>(
      MaterialPageRoute(
        builder: (_) => ProgramSkillWheelView(
          initialCategoryId: family.categoryId,
          isolatedTree: true,
          adding: true,
          source: 'workout_editor_add',
        ),
      ),
    );
    if (pick == null || !mounted) return;
    Navigator.of(context).pop(pick);
  }

  @override
  Widget build(BuildContext context) {
    final bundle = _bundle;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        bottom: false,
        child: _loading
            ? const Center(child: LoadingIndicator())
            : bundle == null || bundle.families.isEmpty
                ? SkillWheelEmptyState(
                    failed: _loadFailed,
                    onBack: () => Navigator.of(context).pop(),
                    onRetry: _retry,
                  )
                : AddProgressionList(
                    families: bundle.families,
                    activeCategoryIds: bundle.activeCategoryIds,
                    lockedCategoryIds: bundle.treeLocks.keys.toSet(),
                    onBack: () => Navigator.of(context).pop(),
                    onOpen: _openTree,
                  ),
      ),
    );
  }
}

/// The list itself: every tree that is not being trained — the ones that
/// can simply start first, the locked ones after them — each saying under
/// its name which of the two it is.
class AddProgressionList extends StatelessWidget {
  final List<WheelFamily> families;
  final Set<String> activeCategoryIds;
  final Set<String> lockedCategoryIds;
  final VoidCallback onBack;
  final void Function(WheelFamily family) onOpen;

  const AddProgressionList({
    super.key,
    required this.families,
    required this.activeCategoryIds,
    required this.lockedCategoryIds,
    required this.onBack,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    // The trees that can simply start come first, the locked ones after
    // them; within each, the wheel's own order.
    final notTraining = [
      for (final family in families)
        if (!activeCategoryIds.contains(family.categoryId)) family,
    ];
    final idle = [
      for (final family in notTraining)
        if (!lockedCategoryIds.contains(family.categoryId)) family,
      for (final family in notTraining)
        if (lockedCategoryIds.contains(family.categoryId)) family,
    ];
    final bottomInset = MediaQuery.of(context).padding.bottom + 32;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 7, 22, 0),
          child: SizedBox(
            height: 44,
            child: Row(
              children: [
                Pressable(
                  onTap: onBack,
                  semanticLabel: 'Back',
                  child: const SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(
                      Icons.arrow_back_ios_new_rounded,
                      size: 22,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                const Expanded(
                  child: Text(
                    'Add progression',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.9,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(22, 4, 22, 8),
          child: Text(
            'Pick a skill tree you’re not training yet.',
            style: TextStyle(
              fontSize: 14.5,
              height: 1.45,
              color: AppColors.textSecondary,
            ),
          ),
        ),
        Expanded(
          child: idle.isEmpty
              ? const Padding(
                  padding: EdgeInsets.fromLTRB(22, 14, 22, 0),
                  child: Text(
                    'You’re already training every skill tree.',
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.55,
                      color: AppColors.textMuted,
                    ),
                  ),
                )
              : ListView.builder(
                  padding: EdgeInsets.fromLTRB(22, 8, 22, bottomInset),
                  itemCount: idle.length,
                  itemBuilder: (context, index) {
                    final family = idle[index];
                    return _TreeRow(
                      family: family,
                      locked: lockedCategoryIds.contains(family.categoryId),
                      last: index == idle.length - 1,
                      onTap: () => onOpen(family),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// One tree: the wheel's own marker for its state — a hollow ring for a
/// tree that could start, the padlock behind an unmet prerequisite — its
/// name, and that state in words.
class _TreeRow extends StatelessWidget {
  final WheelFamily family;
  final bool locked;
  final bool last;
  final VoidCallback onTap;

  const _TreeRow({
    required this.family,
    required this.locked,
    required this.last,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final Widget marker = locked
        ? const Icon(Icons.lock_rounded, size: 14, color: Color(0xFF4A4B52))
        : Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.textPrimary, width: 1.5),
            ),
          );

    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: BoxDecoration(
          border: last
              ? null
              : const Border(bottom: BorderSide(color: AppColors.divider)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Opacity(
                opacity: locked ? 0.7 : 1,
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
                              fontSize: 16.5,
                              fontWeight: FontWeight.w500,
                              letterSpacing: -0.16,
                              height: 1.25,
                              color: locked
                                  ? AppColors.textMuted
                                  : AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            locked ? 'Locked' : 'Not training',
                            style: const TextStyle(
                              fontSize: 12.5,
                              height: 1.25,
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
            const SizedBox(width: 12),
            const Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: Color(0xFF66676E),
            ),
          ],
        ),
      ),
    );
  }
}
