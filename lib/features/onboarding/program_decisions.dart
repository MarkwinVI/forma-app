import '../../data/models/equipment_model.dart';
import '../../data/models/training_program_model.dart';
import 'program_setup_steps.dart';

/// One choice setup made for the user, in the words the loading screen and
/// the summary after it use: what is being decided, why, and the outcome
/// the heading turns into once the program is built.
class ProgramDecision {
  /// "Choosing your training split".
  final String working;

  /// The line under the heading, the same before and after.
  final String why;

  /// "Full-body training, 3 days a week".
  final String done;

  const ProgramDecision({
    required this.working,
    required this.why,
    required this.done,
  });
}

/// The four decisions behind a program, in the order they are shown: the
/// split, the equipment, the balance, the starting level. The first two
/// follow the answers; the last two hold for every program.
List<ProgramDecision> programDecisions(ProgramSetupResult result) => [
      _split(result),
      _equipment(result.equipment),
      const ProgramDecision(
        working: 'Balancing your training',
        why: 'Your workouts cover all five movement patterns to build '
            'well-rounded strength.',
        done: 'Balanced strength development',
      ),
      const ProgramDecision(
        working: 'Finding your starting level',
        why: 'We’ve selected exercises that challenge you at your current '
            'level.',
        done: 'Matched to your strength',
      ),
    ];

ProgramDecision _split(ProgramSetupResult result) {
  final days = result.daysPerWeek;
  final workouts = '$days ${days == 1 ? 'workout' : 'workouts'}';
  final week = '$days ${days == 1 ? 'day' : 'days'} a week';
  final (why, name) = switch (result.split) {
    TrainingProgramType.fullBody => (
        days == 1
            ? 'With 1 workout a week, a full-body routine covers every '
                'movement once. Two or more days is better for progress.'
            : 'With $workouts a week, a full-body routine lets you train '
                'every major muscle group regularly.',
        'Full-body training',
      ),
    TrainingProgramType.pushPull => (
        'With $workouts a week, a push/pull split lets one half recover '
            'while you train the other.',
        'Push/pull training',
      ),
    TrainingProgramType.upperLower => (
        'With $workouts a week, an upper/lower split lets one half recover '
            'while you train the other.',
        'Upper/lower training',
      ),
  };
  return ProgramDecision(
    working: 'Choosing your training split',
    why: why,
    done: '$name, $week',
  );
}

ProgramDecision _equipment(EquipmentAnswer equipment) {
  final (why, done) = switch (equipment.kind) {
    SetupEquipment.fullGym => (
        'We’ve added barbell and dumbbell work to your bodyweight training.',
        'Built for your gym',
      ),
    SetupEquipment.some when equipment.hasWeights => (
        'We’ve added barbell work to your bodyweight training.',
        'Built for your equipment',
      ),
    SetupEquipment.some when equipment.items.isNotEmpty => (
        _homeLine(equipment),
        'No gym required',
      ),
    _ => (
        'Mostly bodyweight. You will need a bar for pull-ups and rows.',
        'Mostly bodyweight',
      ),
  };
  return ProgramDecision(
    working: 'Adapting to your equipment',
    why: why,
    done: done,
  );
}

/// What training at home takes, by name while the list is short enough to
/// read. It only says "all you need" when that is true: with nothing to
/// hang from, the pulling work still needs a bar.
String _homeLine(EquipmentAnswer equipment) {
  final items = equipment.items;
  final hangs = equipment.hasPullUpBar || items.contains(EquipmentItem.rings);
  final named = items.length <= 3
      ? [for (final item in items) item.label.toLowerCase()]
      : ['equipment'];
  if (!hangs) {
    return 'Built around bodyweight and your ${_list(named)}. You will need '
        'a bar for pull-ups and rows.';
  }
  return 'All you need is your ${_list([
        ...named,
        'bodyweight',
        if (!equipment.hasDipBars) 'two chairs for dips',
      ])}.';
}

/// "a", "a and b", "a, b and c".
String _list(List<String> words) => words.length == 1
    ? words.single
    : '${words.sublist(0, words.length - 1).join(', ')} and ${words.last}';
