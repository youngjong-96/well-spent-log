import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../data/services/biometric_service.dart';
import 'new_pin_dialog.dart';
import 'relock_policy.dart';

class LockGate extends ConsumerStatefulWidget {
  const LockGate({required this.child, this.clock, super.key});

  final Widget child;
  final DateTime Function()? clock;

  @override
  ConsumerState<LockGate> createState() => _LockGateState();
}

class _LockGateState extends ConsumerState<LockGate>
    with WidgetsBindingObserver {
  late Future<bool> _hasPinFuture;
  late final RelockPolicy _relock;
  bool _appVisible = false;
  bool _appAdmitted = false;
  bool _unlocked = false;

  @override
  void initState() {
    super.initState();
    _relock = RelockPolicy(clock: widget.clock);
    _hasPinFuture = ref.read(lockServiceProvider).hasPin();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_appVisible) return;
    final promptInFlight = ref.read(deviceAuthProvider).promptInFlight;
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        _relock.onBackground(promptInFlight: promptInFlight);
      case AppLifecycleState.resumed:
        if (_relock.shouldRelock(promptInFlight: promptInFlight)) {
          setState(() {
            _appVisible = false;
            _unlocked = false;
            _hasPinFuture = ref.read(lockServiceProvider).hasPin();
          });
        }
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _hasPinFuture,
      builder: (context, snapshot) {
        final ready = snapshot.connectionState == ConnectionState.done;
        _appVisible = ready && (_unlocked || snapshot.data == false);
        _appAdmitted = _appAdmitted || _appVisible;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (_appAdmitted)
              Offstage(
                offstage: !_appVisible,
                child: ExcludeFocus(
                  excluding: !_appVisible,
                  child: TickerMode(enabled: _appVisible, child: widget.child),
                ),
              ),
            if (!_appVisible)
              if (!ready)
                const Scaffold(body: Center(child: CircularProgressIndicator()))
              else if (snapshot.hasError)
                Scaffold(
                  body: Center(
                    child: TextButton(
                      onPressed: () => setState(() {
                        _hasPinFuture = ref.read(lockServiceProvider).hasPin();
                      }),
                      child: const Text('PIN 확인 다시 시도'),
                    ),
                  ),
                )
              else
                // The gate sits above the app router. Recovery dialogs use
                // this navigator so they can open even on a locked cold start.
                HeroControllerScope.none(
                  child: ScaffoldMessenger(
                    child: Navigator(
                      pages: [
                        MaterialPage<void>(
                          child: _LockScreen(
                            onUnlocked: () => setState(() => _unlocked = true),
                          ),
                        ),
                      ],
                      onDidRemovePage: (_) {},
                    ),
                  ),
                ),
          ],
        );
      },
    );
  }
}

class _LockScreen extends ConsumerStatefulWidget {
  const _LockScreen({required this.onUnlocked});

  final VoidCallback onUnlocked;

  @override
  ConsumerState<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<_LockScreen>
    with WidgetsBindingObserver {
  final _pinController = TextEditingController();
  bool _checking = false;
  bool _authenticating = false;
  bool _showBiometric = false;
  bool _autoPromptPending = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _offerBiometrics();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pinController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _autoPromptPending) {
      _autoPromptPending = false;
      _authenticate(biometricOnly: true);
    }
  }

  Future<void> _offerBiometrics() async {
    final biometrics = ref.read(biometricServiceProvider);
    try {
      if (!await ref.read(settingsStoreProvider).getBiometricUnlockEnabled() ||
          !mounted ||
          await biometrics.biometricAvailability() !=
              BiometricAvailability.available ||
          !mounted) {
        return;
      }
    } catch (_) {
      return;
    }
    setState(() => _showBiometric = true);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle == null || lifecycle == AppLifecycleState.resumed) {
      await _authenticate(biometricOnly: true);
    } else {
      _autoPromptPending = true;
    }
  }

  Future<void> _authenticate({required bool biometricOnly}) async {
    if (_checking || _authenticating) return;
    _autoPromptPending = false;
    setState(() => _authenticating = true);
    final auth = ref.read(deviceAuthProvider);
    final result = await auth.authenticate(
      reason: biometricOnly ? '지문으로 잠금을 해제해 주세요' : 'PIN을 다시 설정하려면 본인 확인이 필요해요',
      biometricOnly: biometricOnly,
    );
    if (!mounted) return;
    try {
      if (result == AuthResult.success) {
        if (!biometricOnly) {
          final pin = await showNewPinDialog(context, allowRemoval: true);
          if (pin == null || !mounted) return;
          final lock = ref.read(lockServiceProvider);
          if (pin.isEmpty) {
            await ref
                .read(settingsStoreProvider)
                .setBiometricUnlockEnabled(false);
            await lock.removePin();
          } else {
            await lock.setPin(pin);
          }
        }
        if (mounted) _completeUnlock();
      } else if (!biometricOnly &&
          (result == AuthResult.noCredentials ||
              result == AuthResult.notEnrolled)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              '이 기기에 화면 잠금이 설정되어 있지 않아 PIN을 다시 설정할 수 없어요. '
              '기기 설정에서 화면 잠금을 설정한 뒤 다시 시도해 주세요.',
            ),
          ),
        );
      } else if (biometricOnly &&
          (result == AuthResult.notAvailable ||
              result == AuthResult.notEnrolled ||
              result == AuthResult.noCredentials)) {
        setState(() => _showBiometric = false);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _errorText = 'PIN 설정을 저장하지 못했어요. 다시 시도해 주세요.');
      }
    } finally {
      if (mounted) setState(() => _authenticating = false);
    }
  }

  void _completeUnlock() {
    _pinController.clear();
    FocusScope.of(context).unfocus();
    widget.onUnlocked();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.lock_outline,
                    size: 42,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 20),
                  Text(
                    '잘쓸결심',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'PIN을 입력해 잠금을 해제하세요.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 28),
                  TextField(
                    controller: _pinController,
                    autofocus: true,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    maxLength: 8,
                    textAlign: TextAlign.center,
                    onSubmitted: (_) => _unlock(),
                    decoration: InputDecoration(
                      labelText: 'PIN',
                      errorText: _errorText,
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _checking || _authenticating ? null : _unlock,
                    icon: _checking
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.lock_open),
                    label: const Text('잠금 해제'),
                  ),
                  if (_showBiometric)
                    OutlinedButton.icon(
                      onPressed: _checking || _authenticating
                          ? null
                          : () => _authenticate(biometricOnly: true),
                      icon: const Icon(Icons.fingerprint),
                      label: const Text('지문으로 열기'),
                    ),
                  TextButton(
                    onPressed: _checking || _authenticating
                        ? null
                        : () => _authenticate(biometricOnly: false),
                    child: const Text('PIN을 잊으셨나요?'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _unlock() async {
    if (_checking || _authenticating || _pinController.text.isEmpty) {
      return;
    }
    setState(() {
      _checking = true;
      _errorText = null;
    });
    try {
      final valid = await ref
          .read(lockServiceProvider)
          .verifyPin(_pinController.text);
      if (!mounted) return;
      if (valid) {
        _completeUnlock();
        return;
      }
      _pinController.clear();
      setState(() {
        _checking = false;
        _errorText = 'PIN이 맞지 않아요.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _checking = false;
        _errorText = 'PIN을 확인하지 못했어요. 다시 시도해 주세요.';
      });
    }
  }
}
