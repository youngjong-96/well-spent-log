import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:well_spent_log/src/data/services/biometric_service.dart';
import 'package:well_spent_log/src/data/services/lock_service.dart';
import 'package:well_spent_log/src/data/settings/settings_store.dart';
import 'package:well_spent_log/src/features/lock/lock_gate.dart';
import 'package:well_spent_log/src/features/manage/security_screen.dart';

class _Biometrics implements BiometricService {
  bool supported = true;
  var availability = BiometricAvailability.available;
  final calls = <bool>[];
  var result = AuthResult.canceled;
  Completer<AuthResult>? pending;

  @override
  Future<bool> isDeviceSupported() async => supported;

  @override
  Future<BiometricAvailability> biometricAvailability() async => availability;

  @override
  Future<AuthResult> authenticate({
    required String reason,
    required bool biometricOnly,
  }) async {
    calls.add(biometricOnly);
    return pending == null ? result : await pending!.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final settings = SettingsStore();
  const lock = LockService();
  late _Biometrics biometrics;
  late DateTime now;
  final fingerprint = find.text('지문으로 열기');
  final forgot = find.text('PIN을 잊으셨나요?');
  final appContent = find.text('App data');
  final pinUnlock = find.widgetWithText(FilledButton, '잠금 해제');

  setUp(() {
    biometrics = _Biometrics();
    now = DateTime.utc(2026);
    SharedPreferences.setMockInitialValues({'onboarding_completed': true});
    FlutterSecureStorage.setMockInitialValues({});
  });

  Future<void> open(
    WidgetTester tester, {
    required bool gate,
    Widget? home,
  }) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [biometricServiceProvider.overrideWithValue(biometrics)],
        child: MaterialApp(
          builder: gate
              ? (context, child) => LockGate(child: child!, clock: () => now)
              : null,
          home:
              home ??
              (gate
                  ? const Scaffold(body: Text('App data'))
                  : const SecurityScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> enterPin(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField).first, '1234');
    await tap(tester, pinUnlock);
  }

  void pause(WidgetTester tester) {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  void resume(WidgetTester tester) {
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  for (final (hasPin, availability, hint) in [
    (false, BiometricAvailability.available, 'PIN을 먼저 설정해 주세요'),
    (true, BiometricAvailability.notAvailable, '이 기기에서 지문 인식을 사용할 수 없어요'),
    (true, BiometricAvailability.notEnrolled, '등록된 지문이 없어요'),
  ]) {
    testWidgets('biometric toggle is disabled: $hint', (tester) async {
      if (hasPin) await lock.setPin('1234');
      biometrics.availability = availability;
      await open(tester, gate: false);
      final tile = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
      expect(tile.onChanged, isNull);
      expect(tile.value, isFalse);
      expect(find.text(hint), findsOneWidget);
      expect(biometrics.calls, isEmpty);
    });
  }

  testWidgets('enabling requires authentication and disabling does not', (
    tester,
  ) async {
    await lock.setPin('1234');
    await open(tester, gate: false);
    biometrics.result = AuthResult.failed;
    await tap(tester, fingerprint);
    expect(await settings.getBiometricUnlockEnabled(), isFalse);
    biometrics.result = AuthResult.success;
    await tap(tester, fingerprint);
    expect(await settings.getBiometricUnlockEnabled(), isTrue);
    await tap(tester, fingerprint);
    expect(await settings.getBiometricUnlockEnabled(), isFalse);
    expect(biometrics.calls, [true, true]);
  });

  testWidgets('removing PIN in settings disables biometrics', (tester) async {
    await lock.setPin('1234');
    await settings.setBiometricUnlockEnabled(true);
    await open(tester, gate: false);
    await tap(tester, find.text('잠금 해제'));
    await tester.enterText(find.byType(TextField), '1234');
    await tap(tester, pinUnlock);
    expect(await lock.hasPin(), isFalse);
    expect(await settings.getBiometricUnlockEnabled(), isFalse);
  });

  testWidgets('the settings prompt does not start the re-lock timer', (
    tester,
  ) async {
    await lock.setPin('1234');
    await open(tester, gate: true, home: const SecurityScreen());
    await enterPin(tester);
    final pending = biometrics.pending = Completer();
    await tester.tap(fingerprint);
    await tester.pump();
    expect(biometrics.calls, [true]);
    pause(tester);
    now = now.add(const Duration(hours: 2));
    pending.complete(AuthResult.success);
    await tester.idle();
    resume(tester);
    await tester.pumpAndSettle();
    expect(forgot, findsNothing);
    expect(fingerprint, findsOneWidget);
    expect(await settings.getBiometricUnlockEnabled(), isTrue);
    expect(biometrics.calls, [true]);
  });

  testWidgets('auto-prompts once, then retry can unlock', (tester) async {
    await lock.setPin('1234');
    await settings.setBiometricUnlockEnabled(true);
    biometrics.pending = Completer();
    await open(tester, gate: true);
    pause(tester);
    now = now.add(const Duration(hours: 2));
    resume(tester);
    biometrics.pending!.complete(AuthResult.canceled);
    await tester.pumpAndSettle();
    expect(biometrics.calls, [true]);
    expect(appContent, findsNothing);
    biometrics.pending = null;
    biometrics.result = AuthResult.success;
    await tap(tester, fingerprint);
    expect(biometrics.calls, [true, true]);
    expect(appContent, findsOneWidget);
  });

  testWidgets('biometric failure leaves PIN entry working', (tester) async {
    await lock.setPin('1234');
    await settings.setBiometricUnlockEnabled(true);
    biometrics.result = AuthResult.failed;
    await open(tester, gate: true);
    expect(biometrics.calls, [true]);
    await enterPin(tester);
    expect(appContent, findsOneWidget);
  });

  testWidgets('unavailable biometrics silently fall back to PIN', (
    tester,
  ) async {
    await lock.setPin('1234');
    await settings.setBiometricUnlockEnabled(true);
    biometrics.availability = BiometricAvailability.notEnrolled;
    await open(tester, gate: true);
    expect(biometrics.calls, isEmpty);
    expect(fingerprint, findsNothing);
    await enterPin(tester);
    expect(appContent, findsOneWidget);
  });

  testWidgets('re-locks at one hour and auto-prompts once on the new screen', (
    tester,
  ) async {
    await lock.setPin('1234');
    await settings.setBiometricUnlockEnabled(true);
    await open(tester, gate: true);
    await enterPin(tester);

    Future<void> backgroundFor(Duration duration) async {
      pause(tester);
      now = now.add(duration);
      resume(tester);
      await tester.pumpAndSettle();
    }

    await backgroundFor(const Duration(minutes: 59));
    expect(appContent, findsOneWidget);
    await backgroundFor(const Duration(hours: 1));
    expect(appContent, findsNothing);
    expect(forgot, findsOneWidget);
    expect(biometrics.calls, [true, true]);
    await enterPin(tester);
    expect(appContent, findsOneWidget);
  });

  testWidgets('device authentication resets PIN and preserves app data', (
    tester,
  ) async {
    await lock.setPin('1234');
    await settings.setLastExpenseSelection(categoryId: 42, paymentMethodId: 17);
    biometrics.result = AuthResult.success;
    await open(tester, gate: true);
    await tap(tester, forgot);
    final fields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), '5678');
    await tester.enterText(fields.at(1), '8765');
    await tap(tester, find.text('저장'));
    expect(find.text('PIN이 서로 달라요.'), findsOneWidget);
    await tester.enterText(fields.at(1), '5678');
    await tap(tester, find.text('저장'));
    expect(biometrics.calls, [false]);
    expect(await lock.verifyPin('1234'), isFalse);
    expect(await lock.verifyPin('5678'), isTrue);
    expect(await settings.getLastCategoryId(), 42);
    expect(await settings.getLastPaymentMethodId(), 17);
    expect(appContent, findsOneWidget);
  });

  testWidgets('device authentication can turn off PIN and biometric unlock', (
    tester,
  ) async {
    await lock.setPin('1234');
    await settings.setBiometricUnlockEnabled(true);
    biometrics.availability = BiometricAvailability.notAvailable;
    biometrics.result = AuthResult.success;
    await open(tester, gate: true);
    await tap(tester, forgot);
    await tap(tester, find.text('PIN 잠금 끄기'));
    expect(await lock.hasPin(), isFalse);
    expect(await settings.getBiometricUnlockEnabled(), isFalse);
    expect(appContent, findsOneWidget);
  });

  for (final unsupported in [true, false]) {
    testWidgets(
      'missing device credentials explain recovery limit ($unsupported)',
      (tester) async {
        await lock.setPin('1234');
        biometrics.supported = !unsupported;
        biometrics.result = AuthResult.noCredentials;
        await open(tester, gate: true);
        await tap(tester, forgot);
        expect(find.textContaining('화면 잠금이 설정되어 있지 않아'), findsOneWidget);
        expect(biometrics.calls, unsupported ? isEmpty : [false]);
        expect(appContent, findsNothing);
        expect(await lock.verifyPin('1234'), isTrue);
      },
    );
  }

  testWidgets('canceled recovery leaves the app locked and PIN intact', (
    tester,
  ) async {
    await lock.setPin('1234');
    await open(tester, gate: true);
    await tap(tester, forgot);
    expect(biometrics.calls, [false]);
    expect(find.byType(AlertDialog), findsNothing);
    expect(appContent, findsNothing);
    expect(await lock.verifyPin('1234'), isTrue);
  });
}
