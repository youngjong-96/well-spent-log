import 'package:flutter_test/flutter_test.dart';
import 'package:well_spent_log/src/features/lock/relock_policy.dart';

void main() {
  late DateTime now;
  late RelockPolicy policy;

  setUp(() {
    now = DateTime.utc(2026);
    policy = RelockPolicy(clock: () => now);
  });

  for (final (elapsed, expected) in [
    (const Duration(minutes: 59, seconds: 59), false),
    (const Duration(hours: 1), true),
    (const Duration(hours: 2), true),
    (const Duration(seconds: -1), false),
  ]) {
    test('re-lock after $elapsed: $expected', () {
      policy.onBackground();
      now = now.add(elapsed);
      policy.onBackground(); // hidden and paused belong to the same interval.
      expect(policy.shouldRelock(), expected);
      expect(policy.shouldRelock(), isFalse);
    });
  }

  test('no background time means no re-lock', () {
    expect(policy.shouldRelock(), isFalse);
  });

  test('prompt suppresses the entire background interval', () {
    policy.onBackground(promptInFlight: true);
    policy.onBackground(); // A second event can arrive after auth returns.
    now = now.add(const Duration(hours: 2));
    expect(policy.shouldRelock(), isFalse);
    policy.onBackground();
    now = now.add(const Duration(hours: 1));
    expect(policy.shouldRelock(), isTrue);
  });
}
