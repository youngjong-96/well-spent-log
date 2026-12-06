import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../data/services/biometric_service.dart';
import '../lock/new_pin_dialog.dart';

class SecurityScreen extends ConsumerStatefulWidget {
  const SecurityScreen({super.key});

  @override
  ConsumerState<SecurityScreen> createState() => _SecurityScreenState();
}

class _SecurityScreenState extends ConsumerState<SecurityScreen> {
  late Future<({bool hasPin, bool biometricEnabled, String? hint})> _status;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _status = _loadStatus();
  }

  Future<({bool hasPin, bool biometricEnabled, String? hint})>
  _loadStatus() async {
    final lock = ref.read(lockServiceProvider);
    final biometrics = ref.read(biometricServiceProvider);
    final settings = ref.read(settingsStoreProvider);
    if (!await lock.hasPin()) {
      return (hasPin: false, biometricEnabled: false, hint: 'PIN을 먼저 설정해 주세요');
    }
    final availability = await biometrics.biometricAvailability();
    return (
      hasPin: true,
      biometricEnabled: await settings.getBiometricUnlockEnabled(),
      hint: switch (availability) {
        BiometricAvailability.available => null,
        BiometricAvailability.notAvailable => '이 기기에서 지문 인식을 사용할 수 없어요',
        BiometricAvailability.notEnrolled => '등록된 지문이 없어요',
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('앱 잠금')),
      body: FutureBuilder(
        future: _status,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done || _saving) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: TextButton(
                onPressed: () => setState(_reload),
                child: const Text('PIN 확인 다시 시도'),
              ),
            );
          }
          final status = snapshot.data!;
          final enabled = status.hasPin;
          return ListView(
            children: [
              ListTile(
                minTileHeight: 68,
                leading: Icon(enabled ? Icons.lock : Icons.lock_open),
                title: Text(enabled ? 'PIN 잠금 사용 중' : 'PIN 잠금 꺼짐'),
                subtitle: const Text('앱을 시작할 때 숫자 PIN을 확인합니다.'),
              ),
              const Divider(height: 24),
              ListTile(
                leading: const Icon(Icons.pin_outlined),
                title: Text(enabled ? 'PIN 변경' : 'PIN 설정'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _setPin(enabled),
              ),
              if (enabled)
                ListTile(
                  leading: const Icon(Icons.lock_open_outlined),
                  title: const Text('잠금 해제'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _removePin,
                ),
              SwitchListTile(
                secondary: const Icon(Icons.fingerprint),
                title: const Text('지문으로 열기'),
                subtitle: status.hint == null ? null : Text(status.hint!),
                value: status.biometricEnabled,
                onChanged: status.hint == null ? _setBiometricUnlock : null,
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _setBiometricUnlock(bool enabled) async {
    if (_saving) return;
    final auth = ref.read(deviceAuthProvider);
    final settings = ref.read(settingsStoreProvider);
    await _savePin(() async {
      if (enabled) {
        final result = await auth.authenticate(
          reason: '지문으로 열기를 켜려면 지문을 확인해 주세요',
          biometricOnly: true,
        );
        if (result != AuthResult.success || !mounted) return;
      }
      await settings.setBiometricUnlockEnabled(enabled);
    }, errorMessage: '지문으로 열기 설정을 저장하지 못했어요.');
  }

  Future<void> _setPin(bool enabled) async {
    if (enabled && !await _confirmCurrentPin('PIN을 변경할까요?', '계속')) {
      return;
    }
    if (!mounted) return;
    final result = await showNewPinDialog(context);
    if (result == null || !mounted) return;
    await _savePin(() => ref.read(lockServiceProvider).setPin(result));
  }

  Future<void> _removePin() async {
    if (!await _confirmCurrentPin('잠금을 해제할까요?', '잠금 해제') || !mounted) {
      return;
    }
    final lock = ref.read(lockServiceProvider);
    final settings = ref.read(settingsStoreProvider);
    await _savePin(() async {
      await settings.setBiometricUnlockEnabled(false);
      await lock.removePin();
    });
  }

  Future<void> _savePin(
    Future<void> Function() save, {
    String errorMessage = 'PIN 설정을 저장하지 못했어요.',
  }) async {
    setState(() => _saving = true);
    try {
      await save();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(errorMessage)));
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _reload();
        });
      }
    }
  }

  Future<bool> _confirmCurrentPin(String title, String action) async {
    var pin = '';
    var checking = false;
    String? errorText;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(title),
          content: TextField(
            autofocus: true,
            obscureText: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (value) => pin = value,
            decoration: InputDecoration(
              labelText: '현재 PIN',
              errorText: errorText,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: checking
                  ? null
                  : () async {
                      setDialogState(() => checking = true);
                      try {
                        final valid = await ref
                            .read(lockServiceProvider)
                            .verifyPin(pin);
                        if (!context.mounted) return;
                        if (valid) {
                          Navigator.pop(context, true);
                          return;
                        }
                        errorText = 'PIN이 맞지 않습니다.';
                      } catch (_) {
                        errorText = 'PIN을 확인하지 못했어요. 다시 시도해 주세요.';
                      }
                      if (context.mounted) {
                        setDialogState(() => checking = false);
                      }
                    },
              child: Text(action),
            ),
          ],
        ),
      ),
    );
    return confirmed == true;
  }
}
