import 'dart:async';

/// How a history download ended, as far as the person waiting is concerned.
enum HistoryOutcome {
  /// The band said it had handed everything over.
  complete,

  /// It stopped early. Everything received is stored; the band still holds the
  /// rest, because nothing is acknowledged before it is saved.
  interrupted,
}

/// A burst that ended without the band's HISTORY_COMPLETE is interrupted even
/// when it delivered thousands of records — and even when it delivered none:
/// "nothing new" and "the link died before the first record" look identical
/// from here, and only one of them may be called a finished sync.
HistoryOutcome historyOutcome({required bool complete}) =>
    complete ? HistoryOutcome.complete : HistoryOutcome.interrupted;

/// The sentence shown for an interrupted download.
String interruptedSyncMessage({
  required int records,
  required bool stillConnected,
}) {
  final kept = records > 0
      ? '$records recording${records == 1 ? '' : 's'} arrived and '
            '${records == 1 ? 'is' : 'are'} saved.'
      : 'No new recordings arrived.';
  final why = stillConnected
      ? 'The band stopped sending before it finished.'
      : 'The Bluetooth link dropped before the band finished.';
  return '$why $kept Anything not yet saved is still on the band.';
}

/// Wait until [isBusy] is false, polling. Throws [TimeoutException] at [limit]
/// so a wedged pass surfaces as an error instead of an endless spinner.
Future<void> waitUntilIdle(
  bool Function() isBusy, {
  required String what,
  Duration limit = const Duration(minutes: 10),
  Duration poll = const Duration(milliseconds: 250),
}) async {
  final watch = Stopwatch()..start();
  while (isBusy()) {
    if (watch.elapsed >= limit) throw TimeoutException('$what is stuck', limit);
    await Future<void>.delayed(poll);
  }
}
