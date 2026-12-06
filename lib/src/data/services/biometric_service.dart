import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';

enum BiometricAvailability { available, notAvailable, notEnrolled }

enum AuthResult {
  success,
  failed,
  canceled,
  notAvailable,
  notEnrolled,
  noCredentials,
  lockedOut,
  error,
}

abstract interface class BiometricService {
  Future<bool> isDeviceSupported();
  Future<BiometricAvailability> biometricAvailability();
  Future<AuthResult> authenticate({
    required String reason,
    required bool biometricOnly,
  });
}

final biometricServiceProvider = Provider<BiometricService>(
  (ref) => LocalBiometricService(),
);

final deviceAuthProvider = Provider<DeviceAuth>(
  (ref) => DeviceAuth(ref.watch(biometricServiceProvider)),
);

// Shared by settings and the lock gate, including when the service is faked.
class DeviceAuth {
  DeviceAuth(this._service);

  final BiometricService _service;
  bool _promptInFlight = false;
  bool get promptInFlight => _promptInFlight;

  Future<AuthResult> authenticate({
    required String reason,
    required bool biometricOnly,
  }) async {
    if (_promptInFlight) return AuthResult.error;
    _promptInFlight = true;
    try {
      if (!biometricOnly && !await _service.isDeviceSupported()) {
        return AuthResult.noCredentials;
      }
      return await _service.authenticate(
        reason: reason,
        biometricOnly: biometricOnly,
      );
    } catch (_) {
      return AuthResult.error;
    } finally {
      _promptInFlight = false;
    }
  }
}

class LocalBiometricService implements BiometricService {
  final _auth = LocalAuthentication();

  @override
  Future<bool> isDeviceSupported() => _auth.isDeviceSupported();

  @override
  Future<BiometricAvailability> biometricAvailability() async {
    try {
      if (!await _auth.canCheckBiometrics) {
        return BiometricAvailability.notAvailable;
      }
      return (await _auth.getAvailableBiometrics()).isEmpty
          ? BiometricAvailability.notEnrolled
          : BiometricAvailability.available;
    } catch (_) {
      return BiometricAvailability.notAvailable;
    }
  }

  @override
  Future<AuthResult> authenticate({
    required String reason,
    required bool biometricOnly,
  }) async {
    try {
      final authenticated = await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: biometricOnly,
      );
      return authenticated ? AuthResult.success : AuthResult.failed;
    } on LocalAuthException catch (error) {
      return switch (error.code) {
        LocalAuthExceptionCode.userCanceled ||
        LocalAuthExceptionCode.systemCanceled ||
        LocalAuthExceptionCode.timeout ||
        LocalAuthExceptionCode.userRequestedFallback => AuthResult.canceled,
        LocalAuthExceptionCode.noBiometricHardware ||
        LocalAuthExceptionCode.biometricHardwareTemporarilyUnavailable =>
          AuthResult.notAvailable,
        LocalAuthExceptionCode.noBiometricsEnrolled => AuthResult.notEnrolled,
        LocalAuthExceptionCode.noCredentialsSet => AuthResult.noCredentials,
        LocalAuthExceptionCode.temporaryLockout ||
        LocalAuthExceptionCode.biometricLockout => AuthResult.lockedOut,
        _ => AuthResult.error,
      };
    } catch (_) {
      return AuthResult.error;
    }
  }
}
