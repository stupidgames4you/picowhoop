import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;

import '../data/db.dart';

enum DeriveJobKind { light, heavy }

/// Serializes derive work using durable queued jobs.
///
/// Derivation only reads records that have already committed locally. It is
/// therefore independent of the Bluetooth offload that may still be adding
/// newer records: a pass scores its durable snapshot, and a later job picks up
/// anything that arrives afterwards. On restart, any interrupted running job
/// is re-queued and resumed.
class DeriveScheduler {
  DeriveScheduler({
    required this.run,
    required this.log,
    required this.onChanged,
    this.lightSettle = const Duration(seconds: 8),
    this.heavySettle = const Duration(seconds: 2),
    this.workoutHoldCap = const Duration(hours: 6),
  });

  final Future<void> Function({required DeriveJobKind kind}) run;
  final void Function(String) log;
  final void Function() onChanged;
  final Duration lightSettle;
  final Duration heavySettle;

  /// Ceiling on the live-workout hold. The hold's whole justification is "a
  /// workout is minutes long and its own results are derived at the end
  /// anyway, so deferring costs nothing" — which inverts the moment the user
  /// forgets to finish the session: capture keeps landing records, every
  /// queued job stays parked, today's `day_result` is never built, and Home
  /// spends the day on "Nothing recorded for today — Sync the band" while the
  /// strap is connected and syncing fine. Past the cap the session is treated
  /// as forgotten and held work drains even though it is still live. Six
  /// hours matches `AppState._kMaxLiveWorkoutAgeMs`, the ceiling past which a
  /// live session row from a previous run is already judged "almost certainly
  /// not something the user is still in".
  final Duration workoutHoldCap;

  bool _offloadActive = false;

  /// True while a live workout is running. Held unlike [_offloadActive]: a
  /// live capture can safely receive lightweight snapshot derives, whereas a
  /// workout's HR/GPS streams need the database and CPU to themselves.
  ///
  /// Heavy derivation spawns an isolate (roughly doubling peak heap) and hits
  /// the DB hard. Nothing used to stop that landing in the middle of a run or
  /// ride — and the existing foreground/background gate is INVERTED for this
  /// case: with the phone mounted on the bars and the screen awake the app IS
  /// foregrounded, so derives ran at their most expensive possible moment,
  /// competing with the GPS stream, the live map and the BLE drain. A workout
  /// is minutes long and its own results are derived at the end anyway, so
  /// deferring costs nothing — as long as the session actually ends; a
  /// forgotten one is bounded by [workoutHoldCap].
  bool _workoutActive = false;

  /// True once [workoutHoldCap] has elapsed on the CURRENT session's hold.
  /// Cleared on release, so the next session holds again from scratch.
  bool _workoutHoldExpired = false;
  Timer? _workoutCapTimer;

  /// The gate the drain actually checks: live workout, cap not yet blown.
  bool get _workoutHeld => _workoutActive && !_workoutHoldExpired;

  // While the app is backgrounded we must NOT run derivation: a derive pass
  // decodes the retained substrate + runs the metric compute, and doing
  // that on a short background BLE wake trips iOS's CPU watchdog
  // (cpu_resource_fatal) or memory jetsam → the app gets terminated. Capture
  // (persist + ACK) is lightweight and keeps running; the derive intent is
  // durable in compute_jobs, so it simply waits and drains on foreground
  // return. (No OS periodic scheduler backs this up — the old WorkManager
  // registration was deliberately removed, see main.dart — so on Android,
  // where the foreground service gives derivation a real budget, backgrounded
  // derives DO run; their cadence is capped by DeriveDebouncer's background
  // tier, not blocked here.) Held exactly like _offloadActive.
  bool _background = false;
  bool _running = false;
  bool _pendingLight = false;
  bool _pendingHeavy = false;
  Timer? _timer;
  Completer<void>? _refreshInFlight;

  Future<void> init() async {
    await LocalDb.recoverComputeJobs();
    await _refreshSnapshot();
    _arm();
  }

  bool get offloadActive => _offloadActive;
  bool get running => _running;
  bool get pendingLight => _pendingLight;
  bool get pendingHeavy => _pendingHeavy;

  Map<String, dynamic> snapshot() => {
    'offload_active': _offloadActive,
    'workout_active': _workoutActive,
    'workout_hold_expired': _workoutHoldExpired,
    'background': _background,
    'running': _running,
    'pending_light': _pendingLight,
    'pending_heavy': _pendingHeavy,
  };

  void markStoredData() {
    unawaited(_enqueue(type: 'derive_light', reason: 'stored_data'));
  }

  void requestHeavy() {
    unawaited(_enqueue(type: 'derive_heavy', reason: 'capture_settled'));
  }

  /// Hold derivation for the duration of a live workout (see [_workoutActive]).
  /// Queued jobs stay durable and drain the moment the session ends.
  void setWorkoutActive(bool active) {
    if (_workoutActive == active) return;
    _workoutActive = active;
    if (active) {
      _timer?.cancel();
      _timer = null;
      _workoutCapTimer?.cancel();
      _workoutCapTimer = Timer(workoutHoldCap, () {
        _workoutHoldExpired = true;
        log(
          '[derive-scheduler] workout still live past the hold cap — '
          'treating it as forgotten; derive may run',
        );
        onChanged();
        _arm();
      });
      log('[derive-scheduler] workout live — holding derive work');
      onChanged();
      return;
    }
    _workoutCapTimer?.cancel();
    _workoutCapTimer = null;
    _workoutHoldExpired = false;
    log('[derive-scheduler] workout ended — derive may run');
    onChanged();
    _arm();
  }

  void setOffloadActive(bool active) {
    if (_offloadActive == active) return;
    _offloadActive = active;
    if (active) {
      log(
        '[derive-scheduler] capture active — allowing light live refreshes; '
        'holding heavy derive work',
      );
      onChanged();
      _arm();
      return;
    }
    log('[derive-scheduler] capture settled — heavy derive may run');
    onChanged();
    _arm();
  }

  /// Foreground/background gate. While backgrounded, derivation is held (heavy
  /// compute on a background BLE wake gets the app killed by the OS). Queued jobs
  /// stay durable and drain when we come back to the foreground.
  void setBackground(bool background) {
    // Only defer derivation on iOS. Android has a foreground service, so we have OS budget.
    final effectiveBackground = !kIsWeb && Platform.isIOS ? background : false;
    if (_background == effectiveBackground) return;
    _background = effectiveBackground;
    if (_background) {
      _timer?.cancel();
      _timer = null;
      log('[derive-scheduler] backgrounded — deferring derive to foreground');
      onChanged();
      return;
    }
    log('[derive-scheduler] foregrounded — draining deferred derive work');
    onChanged();
    _arm();
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
    _workoutCapTimer?.cancel();
    _workoutCapTimer = null;
  }

  Future<void> _enqueue({required String type, required String reason}) async {
    await LocalDb.enqueueDeriveJob(type: type, reason: reason);
    await _refreshSnapshot();
    _arm();
  }

  bool get _webCapture => kIsWeb && _offloadActive;

  void _arm() {
    if (_running || _background || _workoutHeld) return;
    // A derive reads only committed rows. Do not turn a live Bluetooth sync
    // into a gate: it can take minutes, while the saved snapshot can be scored
    // immediately and refreshed again when newer rows land.
    //
    // EXCEPT ON THE WEB, where there is no isolate: a heavy pass runs on the
    // thread that also receives Bluetooth notifications, stalls them past the
    // idle watchdog, and aborts the very download it is waiting on.
    final hasRunnableWork = _pendingLight || (_pendingHeavy && !_webCapture);
    if (!hasRunnableWork) {
      unawaited(_refreshSnapshot());
      return;
    }
    // During a continuous capture this is a throttle rather than a debounce:
    // each incoming packet calls [_arm], but a settled timer must be allowed
    // to fire so Home refreshes from the snapshot every [lightSettle].
    if (_offloadActive && _timer != null) return;
    _timer?.cancel();
    _timer = Timer(_pendingHeavy && !_webCapture ? heavySettle : lightSettle, () {
      unawaited(_drain());
    });
    onChanged();
  }

  Future<void> _drain() async {
    if (_running || _background || _workoutHeld) return;
    _timer?.cancel();
    _timer = null;
    // Heavy jobs have higher queue priority. Both heavy and light work use a
    // durable database snapshot, so off the web neither is blocked by an active
    // capture (see [_arm]).
    final job = await LocalDb.takeNextComputeJob(
      type: _webCapture ? 'derive_light' : null,
    );
    if (job == null) {
      await _refreshSnapshot();
      return;
    }
    final id = job['id']?.toString();
    // Re-check the gates after acquisition. A workout or background transition
    // can land during the DB round trip; capture state deliberately cannot.
    // The job is already marked `running`, so hand it back rather than leaving
    // it claimed.
    final isHeavy = job['type']?.toString() == 'derive_heavy';
    if (_background || _workoutHeld || (_webCapture && isHeavy)) {
      if (id != null && id.isNotEmpty) {
        await LocalDb.requeueComputeJob(id);
      }
      await _refreshSnapshot();
      return;
    }
    final kind = _parseKind(job['type']?.toString());
    _running = true;
    await _refreshSnapshot();
    log(
      '[derive-scheduler] running ${kind == DeriveJobKind.heavy ? "heavy" : "light"} pass',
    );
    try {
      await run(kind: kind);
      if (id != null && id.isNotEmpty) {
        await LocalDb.completeComputeJob(id);
      }
    } catch (e) {
      log('[derive-scheduler] pass failed: $e');
      if (id != null && id.isNotEmpty) {
        await LocalDb.failComputeJob(id, '$e');
      }
    } finally {
      _running = false;
      await _refreshSnapshot();
      if (_pendingHeavy || _pendingLight) _arm();
      onChanged();
    }
  }

  DeriveJobKind _parseKind(String? type) {
    switch (type) {
      case 'derive_heavy':
        return DeriveJobKind.heavy;
      case 'derive_light':
      default:
        return DeriveJobKind.light;
    }
  }

  Future<void> _refreshSnapshot() async {
    // A burst of durable writes can enqueue several jobs before the first
    // `computeJobs` query comes back. Previously every later caller returned
    // immediately while this refresh was in flight, then called `_arm()` from
    // a stale "no pending work" snapshot. Nothing called `_arm()` again once
    // the first query finally observed the jobs, so analysis could remain
    // queued forever until another BLE event happened to arrive.
    //
    // Join the in-flight refresh instead. Every enqueue therefore arms from
    // the same current snapshot, rather than merely avoiding concurrent DB
    // reads at the cost of losing the wake-up.
    final inFlight = _refreshInFlight;
    if (inFlight != null) {
      await inFlight.future;
      return;
    }
    final completed = Completer<void>();
    _refreshInFlight = completed;
    try {
      final jobs = await LocalDb.computeJobs(state: 'queued', limit: 50);
      _pendingLight = jobs.any(
        (job) => job['type']?.toString() == 'derive_light',
      );
      _pendingHeavy = jobs.any(
        (job) => job['type']?.toString() == 'derive_heavy',
      );
    } finally {
      _refreshInFlight = null;
      if (!completed.isCompleted) completed.complete();
      onChanged();
    }
  }
}
