/// Pure range selection for timestamped foreground HR samples.
///
/// Keeping this outside the widget makes the important promise testable: a
/// range is based on elapsed time, not on an assumed sample frequency.
List<int> selectLiveHrWindow(
  List<({int at, int hr})> samples, {
  required DateTime now,
  required Duration window,
}) {
  return [
    for (final sample in selectLiveHrWindowSamples(samples, now: now, window: window))
      sample.hr,
  ];
}

List<({int at, int hr})> selectLiveHrWindowSamples(
  List<({int at, int hr})> samples, {
  required DateTime now,
  required Duration window,
}) {
  final nowMs = now.millisecondsSinceEpoch;
  final minMs = nowMs - window.inMilliseconds;
  return [
    for (final sample in samples)
      if (sample.at >= minMs && sample.at <= nowMs) sample,
  ];
}

/// Stored 1 Hz band HR (`rec_ts` in seconds) plus the foreground live buffer.
/// Foreground wins on any second both of them cover: the band stores the same
/// beat it streamed, and keeping both would count one reading twice.
List<({int at, int hr})> mergeLiveHrWindow({
  required List<({int at, int hr})> foreground,
  required Iterable<Map<String, dynamic>> storedSec,
  required DateTime now,
  required Duration window,
}) {
  final merged = <int, int>{};
  final minMs = now.millisecondsSinceEpoch - window.inMilliseconds;
  final maxMs = now.millisecondsSinceEpoch;
  final liveSeconds = {for (final s in foreground) s.at ~/ 1000};
  for (final row in storedSec) {
    final ts = (row['rec_ts'] as num?)?.toInt();
    final hr = (row['hr'] as num?)?.toInt();
    if (ts == null || hr == null || hr <= 0) continue;
    if (liveSeconds.contains(ts)) continue;
    final at = ts * 1000;
    if (at < minMs || at > maxMs) continue;
    merged[at] = hr;
  }
  for (final sample in foreground) {
    if (sample.at < minMs || sample.at > maxMs) continue;
    merged[sample.at] = sample.hr;
  }
  final keys = merged.keys.toList()..sort();
  return [for (final at in keys) (at: at, hr: merged[at]!)];
}

/// A window that was read once, brought up to date with the beats that arrived
/// since. Runs on every live beat, so it is one linear pass: both inputs are
/// already oldest first. Live wins on any second both cover.
List<({int at, int hr})> mergeLiveBeats({
  required List<({int at, int hr})> loaded,
  required List<({int at, int hr})> live,
  required DateTime now,
  required Duration window,
}) {
  final fresh = selectLiveHrWindowSamples(live, now: now, window: window);
  final liveSeconds = {for (final s in fresh) s.at ~/ 1000};
  final out = <({int at, int hr})>[];
  var i = 0;
  for (final s in selectLiveHrWindowSamples(loaded, now: now, window: window)) {
    if (liveSeconds.contains(s.at ~/ 1000)) continue;
    while (i < fresh.length && fresh[i].at < s.at) {
      out.add(fresh[i++]);
    }
    out.add(s);
  }
  return out..addAll(fresh.skip(i));
}

/// What a range says about itself. [count], [min] and [max] describe EVERY
/// reading in the window; only [points] is thinned for drawing.
typedef HrWindowSummary = ({int count, int? min, int? max, List<int> points});

HrWindowSummary summarizeHr(List<int> values) {
  int? lo, hi;
  for (final v in values) {
    if (lo == null || v < lo) lo = v;
    if (hi == null || v > hi) hi = v;
  }
  return (
    count: values.length,
    min: lo,
    max: hi,
    points: downsampleHrValues(values),
  );
}

/// Keeps chart paint cost bounded on 24 h of 1 Hz data.
///
/// Each bucket keeps its lowest and highest reading, in the order they
/// happened. Taking every nth reading dropped short peaks.
List<int> downsampleHrValues(List<int> values, {int maxPoints = 900}) {
  if (values.length <= maxPoints) return values;
  final buckets = maxPoints ~/ 2;
  final out = <int>[];
  for (var b = 0; b < buckets; b++) {
    final from = b * values.length ~/ buckets;
    final to = (b + 1) * values.length ~/ buckets;
    var lo = from, hi = from;
    for (var i = from + 1; i < to; i++) {
      if (values[i] < values[lo]) lo = i;
      if (values[i] > values[hi]) hi = i;
    }
    out
      ..add(values[lo < hi ? lo : hi])
      ..add(values[lo < hi ? hi : lo]);
  }
  return out;
}
