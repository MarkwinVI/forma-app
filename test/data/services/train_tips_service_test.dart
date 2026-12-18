import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/data/services/train_tips_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final tips = TrainTipsService();

  test('an account that was never set up here has no tips', () async {
    expect(await tips.current('user'), isNull);
  });

  test('each tip shows once, in order, per account', () async {
    await tips.begin('user');
    expect(await tips.current('user'), TrainTip.why);
    expect(await tips.current('other'), isNull);
    expect(await tips.advance('user', TrainTip.why), TrainTip.edit);
    expect(await tips.current('user'), TrainTip.edit);
    expect(await tips.advance('user', TrainTip.edit), isNull);
    expect(await tips.current('user'), isNull);
  });

  test('finishing early drops both', () async {
    await tips.begin('user');
    await tips.finish('user');
    expect(await tips.current('user'), isNull);
  });
}
