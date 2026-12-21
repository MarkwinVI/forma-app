import '../../data/models/equipment_model.dart';
import '../../data/models/training_program_model.dart';
import 'program_setup_steps.dart';

/// One choice setup made for the user, in the words the loading screen
/// uses: what is being decided, and why.
class ProgramDecision {
  /// "Choosing your training split".
  final String working;

  /// The line under the heading.
  final String why;

  const ProgramDecision({required this.working, required this.why});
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
      ),
      const ProgramDecision(
        working: 'Finding your starting level',
        why: 'We’ve selected exercises that challenge you at your current '
            'level.',
      ),
    ];

ProgramDecision _split(ProgramSetupResult result) {
  final days = result.daysPerWeek;
  final workouts = '$days ${days == 1 ? 'workout' : 'workouts'}';
  final why = switch (result.split) {
    TrainingProgramType.fullBody => days == 1
        ? 'With 1 workout a week, a full-body routine covers every '
            'movement once. Two or more days is better for progress.'
        : 'With $workouts a week, a full-body routine lets you train '
            'every major muscle group regularly.',
    TrainingProgramType.pushPull =>
      'With $workouts a week, a push/pull split lets one half recover '
          'while you train the other.',
    TrainingProgramType.upperLower =>
      'With $workouts a week, an upper/lower split lets one half recover '
          'while you train the other.',
  };
  return ProgramDecision(working: 'Choosing your training split', why: why);
}

ProgramDecision _equipment(EquipmentAnswer equipment) {
  final why = switch (equipment.kind) {
    SetupEquipment.fullGym =>
      'We’ve added barbell and dumbbell work to your bodyweight training.',
    SetupEquipment.some when equipment.hasWeights =>
      'We’ve added barbell work to your bodyweight training.',
    SetupEquipment.some when equipment.items.isNotEmpty => _homeLine(equipment),
    _ => 'Mostly bodyweight. You will need a bar for pull-ups and rows.',
  };
  return ProgramDecision(working: 'Adapting to your equipment', why: why);
}

/// Whether the pulling work still wants a bar the user has not got: no
/// gym, no barbell, and nothing to hang from.
bool needsABar(EquipmentAnswer equipment) =>
    equipment.kind != SetupEquipment.fullGym &&
    !equipment.hasWeights &&
    !equipment.hasPullUpBar &&
    !(equipment.isSome && equipment.items.contains(EquipmentItem.rings));

/// A stretch of the finished program's message; [bright] marks the user's
/// own answers and what came of them.
typedef MessagePart = ({String text, bool bright});

/// The whole program in two sentences, for the page that ends setup: the
/// days they train and the split that follows, then what every exercise
/// was fitted to.
List<List<MessagePart>> programMessage(ProgramSetupResult result) {
  MessagePart plain(String text) => (text: text, bright: false);
  MessagePart bright(String text) => (text: text, bright: true);

  final days = result.daysPerWeek;
  final split = switch (result.split) {
    TrainingProgramType.fullBody => 'full-body split',
    TrainingProgramType.pushPull => 'push/pull split',
    TrainingProgramType.upperLower => 'upper/lower split',
  };
  final equipment = result.equipment;
  final items = equipment.isSome
      ? (equipment.items.toList()..sort((a, b) => a.index - b.index))
      : const <EquipmentItem>[];
  final (verb, gear) = switch (equipment.kind) {
    SetupEquipment.fullGym => ('fits', 'your gym'),
    _ when items.isEmpty => ('uses', 'your bodyweight'),
    _ when items.length <= 3 => (
        'fits',
        'your ${_list([for (final item in items) item.label.toLowerCase()])}',
      ),
    _ => ('fits', 'your equipment'),
  };
  return [
    [
      plain('You train '),
      bright('$days ${days == 1 ? 'day' : 'days'} a week'),
      plain(', so we chose a '),
      bright(split),
      plain('.'),
    ],
    [
      plain('Every exercise $verb '),
      bright(gear),
      plain(', starts at '),
      bright('your current strength'),
      plain(', and keeps push, pull, legs and core '),
      bright('in balance'),
      plain('.'),
    ],
  ];
}

/// What training at home takes, by name while the list is short enough to
/// read. It only says "all you need" when that is true: with nothing to
/// hang from, the pulling work still needs a bar.
String _homeLine(EquipmentAnswer equipment) {
  final items = equipment.items;
  final hangs = !needsABar(equipment);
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
