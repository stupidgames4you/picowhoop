// The heart rate arriving RIGHT NOW.
//
// Live HR is not a workout-only quantity: `openSession()` calls
// `enableLiveStreams()` whenever the app is foregrounded with the band
// connected, so a beat is usually a second old while someone is looking at the
// app. It was simply never surfaced outside the workout screen.
//
// THE RULES THIS FILE HOLDS:
//
//   · It OWNS NO TIME. The first version ran a `Timer.periodic` and a heart
//     that pulsed at the measured rate off a repeating controller — which the
//     design-system tests correctly rejected: an endless loop cannot be stopped
//     by the reduced-motion gate, and raw `Duration`s bypass `motion()`. The
//     deeper problem was architectural: the trace also died every time the
//     screen closed. The buffer lives on [AppState] now and this is a pure
//     renderer.
//   · The trace is READINGS, not seconds, and says so. Samples arrive when the
//     band delivers them, so calling it "the last 15 minutes" is only valid
//     when the nominal one-Hz stream has filled that window.
//     about spacing nothing here guarantees.
//   · Absence states its reason and never a number. `AppState.liveHr` returns
//     null past [AppState.liveHrMaxAge], so an unworn band, a dropped link and
//     a backgrounded HR-only downgrade all arrive as null — and each gets the
//     sentence that is true for it.
//   · It repaints ALONE. A 1 Hz stream hung off a `watch` in a parent would
//     rebuild that whole tree once a second for the life of the connection.

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../data/day_label.dart';
import '../data/db.dart';
import '../state/app_state.dart';
import 'profile/devices.dart'
    show HealthSource, deviceIdOf, liveSources, rankSources;
import 'screens/home_screen.dart' show prettyDay;
import 'ui2.dart';
import 'live_hr_window.dart';

/// The newest stored reading, `{rec_ts, hr}`, or null when there is none.
typedef StoredHrReader = Future<Map<String, dynamic>?> Function();

/// Every reading in the window ending now, oldest first.
typedef HrWindowReader = Future<List<({int at, int hr})>> Function(Duration);

/// When a stored reading was taken: "at 07:12" today, and the day as well on
/// any other date — a bare clock time is read as today's.
String storedHrWhen(DateTime at, DateTime now) {
  final clock = '${at.hour.toString().padLeft(2, '0')}:'
      '${at.minute.toString().padLeft(2, '0')}';
  final day = dayLabelOf(at);
  return day == dayLabelOf(now)
      ? 'at $clock'
      : 'on ${prettyDay(day)} at $clock';
}

/// The tap's cycling rule: the next streaming device after [current] in
/// [ranked]'s order, wrapping — a two-device tap is a toggle, a three-device
/// tap is a rotation. Streaming is approximated by "has a trace", which is
/// the same thing [AppState.liveHrTrace] itself reads.
String? _nextDevice(AppState app, List<HealthSource> ranked, String? current) {
  final ids = [
    for (final s in ranked)
      // Resolved once and skipped when null (the phone has no `device` row),
      // rather than force-unwrapped after a trace lookup on that same null.
      if (deviceIdOf(s) case final id?)
        if (app.liveHrTrace(id).isNotEmpty) id,
  ];
  if (ids.isEmpty) return null;
  final i = current == null ? -1 : ids.indexOf(current);
  return ids[(i + 1) % ids.length];
}

/// The live reading as a card: the number, and the recent readings behind it.
class LiveHrCard extends StatelessWidget {
  /// The real one: reads the live stream off [AppState].
  const LiveHrCard({
    super.key,
    this.readStored = LocalDb.latestStoredHr,
    this.readWindow,
  })  : _hr = null,
        _trace = null,
        _preview = false;

  /// A fixed reading, for the gallery. The gallery has no band, no stream and
  /// no Provider above it, and a card that reached for one would either throw
  /// there or force every caller to thread state through. This is the same
  /// widget with its inputs handed to it.
  const LiveHrCard.preview({super.key, required int hr, required List<int> trace})
      : _hr = hr,
        _trace = trace,
        _preview = true,
        readStored = LocalDb.latestStoredHr,
        readWindow = null;

  /// Where the stored reading and the longer windows come from. Replaced only
  /// by tests; null [readWindow] is [AppState.liveHrWindowSamples].
  final StoredHrReader readStored;
  final HrWindowReader? readWindow;

  final int? _hr;
  final List<int>? _trace;
  final bool _preview;

  @override
  Widget build(BuildContext c) {
    if (_preview) {
      return _LiveHrCardBody(
        hr: _hr,
        trace: _trace ?? const [],
        timestamped: null,
        storedRecTs: null,
        preview: true,
      );
    }
    return _LiveHrCardConnected(readStored, readWindow);
  }

  /// No live reading. Three different facts, and only the one the app can
  /// actually see is stated.
  static Widget _absent({required bool paired, required bool connected}) {
    final (String why, String fix) = !paired
        ? ('No band is paired.', 'Pair one from Profile to read live beats.')
        : !connected
            ? (
                'Your band is not connected.',
                'Live beats need an open link — the app connects when you open '
                    'it with the band in range.'
              )
            : (
                'No beat in the last ${AppState.liveHrMaxAge.inSeconds} '
                    'seconds.',
                'The band streams while it is on your wrist and the app is '
                    'open.'
              );
    return StatusCard('No live reading', why,
        fix: fix, icon: LucideIcons.heartOff);
  }
}

/// Watches [AppState.liveHr] and falls back to the newest stored 1 Hz row.
class _LiveHrCardConnected extends StatefulWidget {
  const _LiveHrCardConnected(this.readStored, this.readWindow);
  final StoredHrReader readStored;
  final HrWindowReader? readWindow;

  @override
  State<_LiveHrCardConnected> createState() => _LiveHrCardConnectedState();
}

class _LiveHrCardConnectedState extends State<_LiveHrCardConnected>
    with RevisionReload {
  Map<String, dynamic>? _row;
  bool _failed = false;
  bool _wasLive = false;

  /// A sync can land newer stored beats while this card is open.
  @override
  void reload() {
    if (hasRead(#stored)) _readStored();
  }

  Future<void> _readStored() async {
    final token = beginRead(#stored);
    try {
      final row = await Future.sync(widget.readStored);
      if (!stillNewest(#stored, token)) return;
      setState(() => (_row = row, _failed = false));
    } catch (_) {
      if (!stillNewest(#stored, token)) return;
      setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext c) {
    c.select<AppState, int>((a) => a.liveHrTraceRev);
    final live = c.select<AppState, int?>((a) => a.liveHr);
    final paired = c.select<AppState, bool>((a) => a.isPaired);
    final connected = c.select<AppState, bool>((a) => a.isConnected);
    if (live != null) {
      _wasLive = true;
      final app = c.read<AppState>();
      final timestamped = app.liveHrTraceSamples();
      return _LiveHrCardBody(
        hr: live,
        trace: [for (final s in timestamped) s.hr],
        timestamped: timestamped,
        storedRecTs: null,
        preview: false,
        deviceId: app.liveHrDeviceId,
        readWindow: widget.readWindow,
      );
    }
    // Read when there is first something to fall back FROM, and again each
    // time live beats stop: what was stored at launch is hours old by then.
    if (_wasLive || !hasRead(#stored)) {
      _wasLive = false;
      _readStored();
    }
    final hr = (_row?['hr'] as num?)?.toInt();
    final ts = (_row?['rec_ts'] as num?)?.toInt();
    if (hr != null && hr > 0 && ts != null) {
      return _LiveHrCardBody(
        hr: hr,
        trace: const [],
        timestamped: null,
        storedRecTs: ts,
        preview: false,
        readWindow: widget.readWindow,
      );
    }
    if (_failed) {
      return StatusCard(
        'Could not read saved heart rate',
        'The readings on this device did not open. They have not been deleted.',
        fix: 'Try again',
        onFix: _readStored,
        icon: LucideIcons.heartOff,
      );
    }
    return LiveHrCard._absent(paired: paired, connected: connected);
  }
}

class _LiveHrCardBody extends StatelessWidget {
  const _LiveHrCardBody({
    required this.hr,
    required this.trace,
    required this.timestamped,
    required this.storedRecTs,
    required this.preview,
    this.deviceId,
    this.readWindow,
  });

  final int? hr;
  final List<int> trace;
  final List<({int at, int hr})>? timestamped;
  final int? storedRecTs;
  final bool preview;
  final String? deviceId;
  final HrWindowReader? readWindow;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final hr = this.hr;
    if (hr == null) {
      return LiveHrCard._absent(paired: true, connected: true);
    }
    final stored = storedRecTs != null;
    return Surface(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Icon(LucideIcons.heart, size: 26, color: p.on(C.red)),
          const SizedBox(width: S.x3),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text('$hr', style: F.n48.copyWith(color: p.ink)),
                  const SizedBox(width: S.x2),
                  Text('bpm', style: F.body.copyWith(color: p.ink3)),
                ],
              ),
            ),
          ),
          const SizedBox(width: S.x2),
          if (!preview && !stored &&
              c.select<AppState, bool>((a) => a.liveHrMultiDevice))
            Builder(builder: (c) {
              final app = c.read<AppState>();
              final ranked = rankSources(liveSources(app));
              final id = app.liveHrDeviceId;
              final label = id == null
                  ? 'LIVE'
                  : ranked.firstWhereOrNull((s) => deviceIdOf(s) == id)?.name ??
                      'LIVE';
              return Pressable(
                onTap: () => app.showLiveHrFrom(_nextDevice(app, ranked, id)),
                semanticLabel: 'Showing $label. Tap to switch device.',
                child: Pill(label, C.red, icon: LucideIcons.radio),
              );
            })
          else
            Pill(stored ? 'SAVED' : 'LIVE', C.red,
                icon: stored ? LucideIcons.database : LucideIcons.radio),
        ]),
        if (stored && storedRecTs != null) ...[
          const SizedBox(height: S.x2),
          Text(
            'Last band reading saved '
            '${storedHrWhen(DateTime.fromMillisecondsSinceEpoch(storedRecTs! * 1000), DateTime.now())} — '
            'live beats appear when the strap is connected and on your wrist.',
            style: F.cap.copyWith(color: p.ink3),
          ),
        ],
        if (stored || trace.length > 2)
          // Keyed: the caption above comes and goes, and without it the chart
          // would lose the range the user picked each time.
          _LiveRangeChart(
            key: const ValueKey('live-hr-range'),
            trace: trace,
            timestamped: timestamped,
            preferStored: stored,
            deviceId: deviceId,
            readWindow: readWindow,
          ),
      ]),
    );
  }
}

class _LiveRangeChart extends StatefulWidget {
  const _LiveRangeChart({
    super.key,
    required this.trace,
    this.timestamped,
    this.preferStored = false,
    this.deviceId,
    this.readWindow,
  });
  final List<int> trace;
  final List<({int at, int hr})>? timestamped;
  final bool preferStored;
  final String? deviceId;
  final HrWindowReader? readWindow;

  @override
  State<_LiveRangeChart> createState() => _LiveRangeChartState();
}

class _LiveRangeChartState extends State<_LiveRangeChart> with RevisionReload {
  /// How old the stored half of a long window may get while beats arrive. The
  /// beats themselves are merged as they land; this only picks up what a sync
  /// wrote. Checked when a beat rebuilds the card, so there is no timer.
  static const _staleAfterMs = 60000;

  late int _rangeMinutes = widget.preferStored ? 60 : 15;
  List<({int at, int hr})>? _loaded;
  int _readAtMs = 0;
  bool _failed = false;

  Duration get _window => Duration(minutes: _rangeMinutes);
  bool get _long => _rangeMinutes > 15;

  @override
  void initState() {
    super.initState();
    _readWindow();
  }

  @override
  void reload() => _readWindow();

  @override
  void didUpdateWidget(_LiveRangeChart old) {
    super.didUpdateWidget(old);
    if (widget.deviceId != old.deviceId && widget.deviceId != null) {
      // Another device's beats are in the loaded window. One card, one device.
      if (old.deviceId != null) _loaded = null;
      _readWindow();
    } else if (widget.preferStored != old.preferStored) {
      // Live just ended: fifteen minutes of nothing is not worth opening on.
      if (widget.preferStored && !_long) _rangeMinutes = 60;
      _readWindow();
    } else if (DateTime.now().millisecondsSinceEpoch - _readAtMs >
        _staleAfterMs) {
      _readWindow();
    }
  }

  Future<void> _readWindow() async {
    if (!_long) return;
    final token = beginRead(#window);
    final window = _window;
    _readAtMs = DateTime.now().millisecondsSinceEpoch;
    try {
      final read =
          widget.readWindow ?? context.read<AppState>().liveHrWindowSamples;
      final samples = await read(window);
      if (!stillNewest(#window, token)) return;
      setState(() => (_loaded = samples, _failed = false));
    } catch (_) {
      // Off this frame: a throw above lands while the card is still building.
      await Future<void>.value();
      if (!stillNewest(#window, token)) return;
      setState(() => _failed = true);
    }
  }

  void _pickRange(int minutes) {
    setState(() {
      _rangeMinutes = minutes;
      _loaded = null;
      _failed = false;
    });
    _readWindow();
  }

  @override
  Widget build(BuildContext context) {
    final p = P.of(context);
    final label = _rangeMinutes == 1440
        ? '24 hours'
        : _rangeMinutes == 60
            ? 'hour'
            : '15 minutes';
    if (!_long) {
      const cap = AppState.liveHrTraceMax;
      final visible = widget.timestamped == null
          ? (widget.trace.length <= cap
              ? widget.trace
              : widget.trace.sublist(widget.trace.length - cap))
          : selectLiveHrWindow(
              widget.timestamped!,
              now: DateTime.now(),
              window: _window,
            );
      return _chartBody(
        p,
        summary: summarizeHr(visible),
        footnote:
            'Showing ${visible.length} foreground live readings for the last '
            '$label (${visible.length < cap ? 'available samples' : 'buffer full'}).',
      );
    }

    final summary = summarizeHr([
      for (final s in mergeLiveBeats(
        loaded: _loaded ?? const [],
        live: widget.timestamped ?? const [],
        now: DateTime.now(),
        window: _window,
      ))
        s.hr,
    ]);
    return _chartBody(
      p,
      summary: summary,
      failed: _failed,
      footnote: _failed
          ? 'Could not read stored heart rate for the last $label. '
              '${summary.count} readings shown.'
          : _loaded != null
              ? 'Showing ${summary.count} band HR samples for the last $label '
                  '(stored 1 Hz history plus any foreground live readings). '
                  'Coverage depends on wear and sync — not a clinical record.'
              : 'Loading stored band heart rate for the last $label…',
    );
  }

  Widget _chartBody(
    P p, {
    required HrWindowSummary summary,
    required String footnote,
    bool failed = false,
  }) {
    final values = summary.points;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: S.x3),
      SegmentedButton<int>(
        segments: const [
          ButtonSegment(value: 15, label: Text('15m')),
          ButtonSegment(value: 60, label: Text('1h')),
          ButtonSegment(value: 1440, label: Text('1d')),
        ],
        selected: {_rangeMinutes},
        onSelectionChanged: (s) => _pickRange(s.first),
      ),
      const SizedBox(height: S.x2),
      SizedBox(
        height: 56,
        child: values.length > 2
            ? CustomPaint(
                painter: LineChart(
                  [for (final v in values) v.toDouble()],
                  C.red,
                  fill: false,
                ),
                size: Size.infinite,
              )
            : Center(
                child: Text(
                  values.isEmpty ? 'No HR in this window yet' : 'Need more samples',
                  style: F.cap.copyWith(color: p.ink3),
                ),
              ),
      ),
      const SizedBox(height: S.x2),
      Text(footnote, style: F.over.copyWith(color: p.ink3)),
      if (failed)
        TextButton(onPressed: _readWindow, child: const Text('Try again')),
      if (summary.count > 2)
        Text(
          '${summary.min}–${summary.max} bpm',
          style: F.over.copyWith(color: p.ink3),
        ),
    ]);
  }
}
