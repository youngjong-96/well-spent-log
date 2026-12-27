import 'package:shared_preferences/shared_preferences.dart';

class SettingsStore {
  // Calendar month of dismissal or opening (YYYY-MM), not the report month.
  static const _recapKey = 'last_seen_recap_month';

  Future<String?> getLastSeenRecapMonth() async =>
      (await _preferences).getString(_recapKey);

  Future<void> setLastSeenRecapMonth(String month) async {
    if (!await (await _preferences).setString(_recapKey, month)) {
      throw StateError('Could not save recap month.');
    }
  }

  Future<bool> getOnboardingCompleted() async =>
      (await _preferences).getBool('onboarding_completed') ?? false;

  Future<void> setOnboardingCompleted() async {
    if (!await (await _preferences).setBool('onboarding_completed', true)) {
      throw StateError('Could not save onboarding completion.');
    }
  }

  Future<bool> getFirstRecordHintPending() async =>
      (await _preferences).getBool('first_record_hint_pending') ?? false;

  Future<void> setFirstRecordHintPending(bool value) async {
    if (!await (await _preferences).setBool(
      'first_record_hint_pending',
      value,
    )) {
      throw StateError('Could not save first record hint.');
    }
  }

  static const _weeklyTotalsVisibleKey = 'weekly_totals_visible';
  static const _lastCategoryIdKey = 'last_category_id';
  static const _lastPaymentMethodIdKey = 'last_payment_method_id';
  static const _themeModeKey = 'theme_mode';
  static const _budgetAlertsEnabledKey = 'budget_alerts_enabled';

  Future<SharedPreferences> get _preferences => SharedPreferences.getInstance();

  // Backup scheduling and history stay on this device, outside JSON backups.
  Future<bool> getAutoBackupEnabled() async =>
      (await _preferences).getBool('auto_backup_enabled') ?? true;

  Future<void> setAutoBackupEnabled(bool enabled) async {
    if (!await (await _preferences).setBool('auto_backup_enabled', enabled)) {
      throw StateError('Could not save auto backup preference.');
    }
  }

  Future<DateTime?> getLastBackupAt() async {
    final value = (await _preferences).getString('last_backup_at');
    return value == null ? null : DateTime.tryParse(value);
  }

  Future<void> setLastBackupAt(DateTime date) async {
    if (!await (await _preferences).setString(
      'last_backup_at',
      date.toIso8601String(),
    )) {
      throw StateError('Could not save backup date.');
    }
  }

  Future<String?> getLastAutoBackupMonthKey() async =>
      (await _preferences).getString('last_auto_backup_month_key');

  Future<void> setLastAutoBackupMonthKey(String key) async {
    if (!await (await _preferences).setString(
      'last_auto_backup_month_key',
      key,
    )) {
      throw StateError('Could not save auto backup month.');
    }
  }

  Future<bool> markFirstAutoBackupNotice() async {
    final preferences = await _preferences;
    if (preferences.getBool('auto_backup_notice_shown') ?? false) return false;
    return preferences.setBool('auto_backup_notice_shown', true);
  }

  // Device security preference. Keep it out of JSON backup and restore.
  static const _biometricUnlockKey = 'biometric_unlock_enabled';

  Future<bool> getBiometricUnlockEnabled() async =>
      (await _preferences).getBool(_biometricUnlockKey) ?? false;

  Future<void> setBiometricUnlockEnabled(bool enabled) async {
    if (!await (await _preferences).setBool(_biometricUnlockKey, enabled)) {
      throw StateError('Could not save biometric unlock preference.');
    }
  }

  Future<bool> getBudgetAlertsEnabled() async =>
      (await _preferences).getBool(_budgetAlertsEnabledKey) ?? true;

  Future<void> setBudgetAlertsEnabled(bool enabled) async {
    if (!await (await _preferences).setBool(_budgetAlertsEnabledKey, enabled)) {
      throw StateError('Could not save budget alert preference.');
    }
  }

  Future<bool> getWeeklyTotalsVisible() async {
    return (await _preferences).getBool(_weeklyTotalsVisibleKey) ?? true;
  }

  Future<void> setWeeklyTotalsVisible(bool visible) async {
    final saved = await (await _preferences).setBool(
      _weeklyTotalsVisibleKey,
      visible,
    );
    if (!saved) throw StateError('Could not save weekly totals visibility.');
  }

  Future<int?> getLastCategoryId() async {
    return (await _preferences).getInt(_lastCategoryIdKey);
  }

  Future<int?> getLastPaymentMethodId() async {
    return (await _preferences).getInt(_lastPaymentMethodIdKey);
  }

  Future<void> setLastExpenseSelection({
    required int categoryId,
    required int paymentMethodId,
  }) async {
    final preferences = await _preferences;
    await preferences.setInt(_lastCategoryIdKey, categoryId);
    await preferences.setInt(_lastPaymentMethodIdKey, paymentMethodId);
  }

  Future<String> getThemeMode() async {
    return (await _preferences).getString(_themeModeKey) ?? 'system';
  }

  Future<void> setThemeMode(String value) async {
    await (await _preferences).setString(_themeModeKey, value);
  }
}
