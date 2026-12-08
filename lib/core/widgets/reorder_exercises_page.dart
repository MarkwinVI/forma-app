import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';
import 'polished.dart';

/// One draggable row on [ReorderExercisesPage].
class ReorderExerciseEntry {
  /// Stable identity — returned to the caller in the new order.
  final String id;
  final String name;
  final IconData icon;

  const ReorderExerciseEntry({
    required this.id,
    required this.name,
    required this.icon,
  });
}

/// A block of rows that reorder among themselves. Exercises never cross from
/// one block into another — skill work stays ahead of the main lifts.
class ReorderExercisesSection {
  final String? title;
  final List<ReorderExerciseEntry> entries;

  const ReorderExercisesSection({this.title, required this.entries});
}

/// Shared drag-to-reorder page, used both by the live workout and by the
/// program's workout editor so reordering feels identical in both places.
///
/// There is nothing to save: every drag that lands is handed to
/// [onChanged] at once, as a list of id lists — one per section, in the
/// order they now stand — and leaving the page is only leaving it.
class ReorderExercisesPage extends StatefulWidget {
  final List<ReorderExercisesSection> sections;

  /// A line under the list, where there is something the order needs said
  /// about it. Most of the time the list speaks for itself.
  final String? footnote;

  /// Told the whole new order each time a row lands somewhere else.
  final ValueChanged<List<List<String>>> onChanged;

  const ReorderExercisesPage({
    super.key,
    required this.sections,
    required this.onChanged,
    this.footnote,
  });

  /// Total rows across every section; fewer than two means there is nothing
  /// to reorder and the page is not worth opening.
  static int entryCount(List<ReorderExercisesSection> sections) =>
      sections.fold(0, (sum, section) => sum + section.entries.length);

  @override
  State<ReorderExercisesPage> createState() => _ReorderExercisesPageState();
}

class _ReorderExercisesPageState extends State<ReorderExercisesPage> {
  late final List<List<ReorderExerciseEntry>> _sections;

  @override
  void initState() {
    super.initState();
    _sections = [
      for (final section in widget.sections) List.of(section.entries),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.bg,
        surfaceTintColor: AppColors.bg,
        elevation: 0,
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(
            Icons.chevron_left_rounded,
            size: 30,
            color: AppColors.textPrimary,
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text(
          'Reorder exercises',
          style: TextStyle(
            fontSize: 17.5,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
            letterSpacing: -0.2,
          ),
        ),
        titleSpacing: 0,
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                children: [
                  for (var s = 0; s < _sections.length; s++) ...[
                    if (widget.sections[s].title != null)
                      SectionHeader(title: widget.sections[s].title!),
                    SurfaceCard(
                      clip: true,
                      child: ReorderableListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        buildDefaultDragHandles: false,
                        itemCount: _sections[s].length,
                        // A tap in the hand the moment a row lifts.
                        onReorderStart: (_) => HapticFeedback.mediumImpact(),
                        onReorder: (oldIndex, newIndex) {
                          if (newIndex > oldIndex) newIndex -= 1;
                          if (newIndex == oldIndex) return;
                          setState(() {
                            final list = _sections[s];
                            list.insert(newIndex, list.removeAt(oldIndex));
                          });
                          widget.onChanged([
                            for (final section in _sections)
                              [for (final entry in section) entry.id],
                          ]);
                        },
                        proxyDecorator: (child, _, __) => Material(
                          color: AppColors.surface2,
                          borderRadius: BorderRadius.circular(14),
                          child: child,
                        ),
                        itemBuilder: (context, index) => _ReorderRow(
                          key: ValueKey(_sections[s][index].id),
                          entry: _sections[s][index],
                          index: index,
                        ),
                      ),
                    ),
                  ],
                  if (widget.footnote case final footnote?)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(2, 14, 2, 0),
                      child: Text(
                        footnote,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textMuted,
                          height: 1.5,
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

class _ReorderRow extends StatelessWidget {
  final ReorderExerciseEntry entry;
  final int index;

  const _ReorderRow({
    super.key,
    required this.entry,
    required this.index,
  });

  @override
  Widget build(BuildContext context) {
    // The whole row drags at once from wherever it is touched; the handle
    // it ends in is only the sign of that.
    return ReorderableDragStartListener(
      index: index,
      child: _row(),
    );
  }

  Widget _row() {
    return Container(
      height: 56,
      decoration: BoxDecoration(
        border: index > 0
            ? const Border(top: BorderSide(color: AppColors.divider))
            : null,
      ),
      child: Row(
        children: [
          const SizedBox(width: 16),
          IconTile(icon: entry.icon, size: 38),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              entry.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
                letterSpacing: -0.15,
              ),
            ),
          ),
          const SizedBox(
            width: 44,
            height: 44,
            child: Icon(
              Icons.drag_handle_rounded,
              size: 19,
              color: AppColors.textMuted,
              semanticLabel: 'Drag to reorder',
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
    );
  }
}
