class AutoBackupPolicy {
  static String monthKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}';

  static String? shouldRunNow(
    DateTime now,
    String? lastAutoBackupMonthKey,
    bool enabled,
  ) {
    if (!enabled) return null;
    final lastDay = DateTime(now.year, now.month + 1, 0);
    final target = now.day == lastDay.day
        ? lastDay
        : DateTime(now.year, now.month, 0);
    final key = monthKey(target);
    return lastAutoBackupMonthKey == null ||
            lastAutoBackupMonthKey.compareTo(key) < 0
        ? key
        : null;
  }
}
