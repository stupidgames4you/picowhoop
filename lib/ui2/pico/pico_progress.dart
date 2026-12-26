/// Words for whatever the app is busy with, so no screen just says "working".
library;

import '../../state/app_state.dart';

/// What the running step is, with how far along it is where that is known.
/// Null when nothing is running.
({String word, String line, double? value})? syncProgress(AppState? a) {
  if (a == null) return null;
  ({String word, String line, double? value}) sending() =>
      (word: 'Sending', line: 'Sending to Apple Health', value: null);
  ({String word, String line, double? value}) copying() {
    final n = (a.syncSnapshot['records_seen'] as num?)?.toInt() ?? 0;
    return (
      word: 'Copying',
      line: n > 0
          ? 'Copying from your band, $n readings so far'
          : 'Copying from your band',
      value: null,
    );
  }

  ({String word, String line, double? value}) scoring() {
    final total = a.deriveProgressTotal, i = a.deriveProgressIndex;
    if (total < 1) {
      return (word: 'Scoring', line: 'Working out your numbers', value: null);
    }
    return (
      word: 'Day $i of $total',
      line: 'Working out your days, $i of $total done',
      value: (i / total).clamp(0, 1).toDouble(),
    );
  }

  switch (a.manualSyncPhase) {
    case ManualSyncPhase.connecting:
      return (word: 'Connecting', line: 'Looking for your band', value: null);
    case ManualSyncPhase.downloading:
    case ManualSyncPhase.resuming:
      return copying();
    case ManualSyncPhase.exporting:
      return sending();
    case ManualSyncPhase.processing:
      return scoring();
    default:
      break;
  }
  if (a.deriving || a.derivePending) return scoring();
  return a.syncingNow ? copying() : null;
}

String syncWord(AppState? a) => syncProgress(a)?.word ?? 'Updating';
