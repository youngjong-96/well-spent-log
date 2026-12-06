class RelockPolicy {
  RelockPolicy({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  static const threshold = Duration(hours: 1);

  final DateTime Function() _clock;
  DateTime? _backgroundedAt;
  bool _suppressBackground = false;

  void onBackground({bool promptInFlight = false}) {
    if (promptInFlight) {
      _suppressBackground = true;
      _backgroundedAt = null;
    }
    if (!_suppressBackground) _backgroundedAt ??= _clock();
  }

  bool shouldRelock({bool promptInFlight = false}) {
    final backgroundedAt = _backgroundedAt;
    _backgroundedAt = null;
    _suppressBackground = false;
    return !promptInFlight &&
        backgroundedAt != null &&
        _clock().difference(backgroundedAt) >= threshold;
  }
}
