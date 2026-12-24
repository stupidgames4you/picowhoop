/// A Shortcuts intent can launch the app before its stored pairing has loaded.
/// Keep the one-shot request in memory until initialization completes instead
/// of treating that brief loading state as an unpaired device.
class ManualSyncRequestGate {
  bool _pending = false;

  bool get pending => _pending;

  void request({required bool initialized, required void Function() start}) {
    _pending = true;
    if (initialized) _drain(start);
  }

  void initializationFinished(void Function() start) => _drain(start);

  void _drain(void Function() start) {
    if (!_pending) return;
    _pending = false;
    start();
  }
}
