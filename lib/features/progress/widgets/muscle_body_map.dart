import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:muscle_mapper/muscle_mapper.dart';
import 'package:xml/xml.dart';

import '../../../core/theme/app_colors.dart';
import '../insights_metrics.dart';

/// The fill for each level of [MuscleSets.level]: untrained grey, then
/// three blues up to the accent, far enough apart to tell at a glance on a
/// figure a few points wide.
const muscleLevelColors = [
  Color(0xFF2A2A2F),
  Color(0xFF24396B),
  Color(0xFF2F57B0),
  AppColors.accentPrimary,
];

/// The regions of the drawing each group colours. The drawing is finer than
/// the groups — three heads of the triceps, two of the biceps — so a group
/// fills several regions the same colour.
const _regions = <InsightMuscle, List<Muscle>>{
  InsightMuscle.lats: [Muscle.lats],
  InsightMuscle.shoulders: [
    Muscle.anteriorDeltoid,
    Muscle.lateralDeltoid,
    Muscle.posteriorDeltoid,
  ],
  InsightMuscle.chest: [Muscle.upperPectoralis, Muscle.midLowerPectoralis],
  InsightMuscle.abdominals: [
    Muscle.upperAbdominals,
    Muscle.lowerAbdominals,
    Muscle.obliques,
  ],
  InsightMuscle.biceps: [Muscle.longHeadBicep, Muscle.shortHeadBicep],
  InsightMuscle.triceps: [
    Muscle.longHeadTriceps,
    Muscle.lateralHeadTriceps,
    Muscle.medialHeadTriceps,
  ],
  InsightMuscle.upperBack: [
    Muscle.upperTrapezius,
    Muscle.trapsMiddle,
    Muscle.lowerTrapezius,
  ],
  InsightMuscle.forearms: [Muscle.wristFlexors, Muscle.wristExtensors],
  InsightMuscle.quads: [
    Muscle.outerQuadricep,
    Muscle.rectusFemoris,
    Muscle.innerQuadricep,
  ],
  InsightMuscle.glutes: [Muscle.gluteusMaximus, Muscle.gluteusMedius],
  InsightMuscle.lowerBack: [Muscle.lowerBack],
  InsightMuscle.hamstrings: [
    Muscle.lateralHamstrings,
    Muscle.medialHamstrings,
  ],
  InsightMuscle.calves: [Muscle.gastrocnemius, Muscle.soleus],
};

/// Which side of the body a drawing shows.
enum BodySide { front, back }

/// One side of the body with each muscle group filled by its level.
///
/// The drawing is muscle_mapper's minimal figure, male or female (the two
/// share a canvas and their regions). The package's own
/// widget stacks a flat tinted layer per muscle, which loses the lines
/// between neighbours, so the SVG is recoloured here instead: every region
/// gets its level's fill and a stroke in the panel colour that reads as a
/// gap.
class MuscleBodyMap extends StatefulWidget {
  final BodySide side;

  /// The female figure instead of the male one.
  final bool female;

  /// Level 0–3 per group; a group left out is level 0.
  final Map<InsightMuscle, int> levels;

  /// The colour behind the figure — the strokes between muscles take it.
  final Color background;

  const MuscleBodyMap({
    super.key,
    required this.side,
    this.female = false,
    required this.levels,
    this.background = AppColors.surface,
  });

  /// The drawing's own proportions, so callers can size the box to it.
  static const aspectRatio = 676.49 / 1203.49;

  @override
  State<MuscleBodyMap> createState() => _MuscleBodyMapState();
}

class _MuscleBodyMapState extends State<MuscleBodyMap> {
  /// The raw drawings, kept once read so the second visit paints at once.
  static final _sources = <String, String>{};

  late String? _source = _sources[_asset];

  String get _asset => muscleBodyAsset(widget.side, female: widget.female);

  /// The coloured drawing, rebuilt only when the levels change: a rebuild
  /// of the sheet for any other reason hands flutter_svg the same string,
  /// so it keeps the picture it has instead of decoding it again.
  String? _colored;

  @override
  void initState() {
    super.initState();
    if (_source == null) _load();
  }

  @override
  void didUpdateWidget(covariant MuscleBodyMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.side != widget.side || oldWidget.female != widget.female) {
      _source = _sources[_asset];
      _colored = null;
      if (_source == null) _load();
    } else if (!mapEquals(oldWidget.levels, widget.levels) ||
        oldWidget.background != widget.background) {
      _colored = null;
    }
  }

  Future<void> _load() async {
    final asset = _asset;
    try {
      final source = await rootBundle.loadString(asset);
      _sources[asset] = source;
      if (mounted && _asset == asset) setState(() => _source = source);
    } catch (_) {
      // A missing drawing leaves the box empty; the table under it still
      // says everything the figure would.
    }
  }

  @override
  Widget build(BuildContext context) {
    final source = _source;
    if (source == null) return const SizedBox.expand();
    return SvgPicture.string(
      _colored ??= colorMuscleSvg(
        source,
        levels: widget.levels,
        background: widget.background,
      ),
      fit: BoxFit.contain,
      excludeFromSemantics: true,
    );
  }
}

/// Where muscle_mapper keeps the drawing of one [side] of a figure. The
/// package names its female files "muscles", its male ones "muscle".
@visibleForTesting
String muscleBodyAsset(BodySide side, {required bool female}) {
  final view = side == BodySide.front ? 'front' : 'back';
  return 'packages/muscle_mapper/lib/src/assets/minimal/'
      '${female ? 'female_${view}_muscles' : 'male_${view}_muscle'}'
      '_anatomy.svg';
}

/// [svg] with every region filled for its group's level. Shapes outside any
/// group (hands, feet, neck, shins) stay the untrained grey, and the body
/// outline is a hairline with no fill.
@visibleForTesting
String colorMuscleSvg(
  String svg, {
  required Map<InsightMuscle, int> levels,
  required Color background,
}) {
  final document = XmlDocument.parse(svg);
  final gap = _hex(background);

  for (final path in document.findAllElements('path')) {
    path.setAttribute('fill', _hex(muscleLevelColors[0]));
    path.setAttribute('stroke', gap);
    path.setAttribute('stroke-width', '1.6');
  }

  // The few loose strokes in the drawing (the line down the abdomen) are
  // gaps too, not marks of their own.
  for (final line in document.findAllElements('line')) {
    line.setAttribute('stroke', gap);
  }

  final fillById = <String, String>{
    for (final entry in _regions.entries)
      for (final region in entry.value)
        for (final id in region.svgIds)
          id: _hex(muscleLevelColors[(levels[entry.key] ?? 0).clamp(0, muscleLevelColors.length - 1)]),
  };
  for (final element in document.descendantElements) {
    final id = element.getAttribute('id');
    if (id == null) continue;
    if (id == 'body') {
      for (final path in element.findAllElements('path')) {
        path.setAttribute('fill', 'none');
        path.setAttribute('stroke', _hex(AppColors.surface3));
      }
      continue;
    }
    final fill = fillById[id];
    if (fill == null) continue;
    for (final path in element.findAllElements('path')) {
      path.setAttribute('fill', fill);
    }
  }
  return document.toXmlString();
}

String _hex(Color color) {
  final rgb = color.toARGB32() & 0xFFFFFF;
  return '#${rgb.toRadixString(16).padLeft(6, '0')}';
}
