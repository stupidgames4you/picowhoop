import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../data/db.dart';
import '../../state/app_state.dart';
import '../sync_health.dart';
import '../theme.dart';

Future<Map<String, dynamic>> _localStorageSnapshot() async {
  final raw = await LocalDb.rawStats();
  final decodedDays = await LocalDb.countDecodedCalendarDays();
  final derivedDays = await LocalDb.countDerivedDays();
  final jobs = await LocalDb.computeJobs(limit: 8);
  return {
    'decoded_onehz': raw['decoded_onehz'],
    'decoded_days': decodedDays,
    'legacy_samples': raw['legacy_samples'],
    'derived_days': derivedDays,
    'jobs': jobs,
  };
}

String _deriveStageDetail(AppState app) {
  final total = app.deriveProgressTotal;
  final index = app.deriveProgressIndex;
  final todo = total > 0
      ? total
      : (app.deriveDiagnostics['todo_days'] as int? ?? 0);
  if (todo <= 0) return 'Calculating sleep, recovery and strain';
  if (index <= 0) return 'Pass set up — 0 of $todo days scored so far';
  final pct = ((index / todo) * 100).round().clamp(0, 100);
  return 'About $pct% — day $index of $todo';
}

/// Holds the storage counts across rebuilds. They are several whole-table
/// scans, and this screen rebuilds on every Bluetooth notification, so asking
/// from `build` made the scans compete with the sync being watched.
class _StorageSnapshot extends StatefulWidget {
  const _StorageSnapshot({required this.revision, required this.builder});

  final String revision;
  final AsyncWidgetBuilder<Map<String, dynamic>> builder;

  @override
  State<_StorageSnapshot> createState() => _StorageSnapshotState();
}

class _StorageSnapshotState extends State<_StorageSnapshot> {
  late Future<Map<String, dynamic>> _future = _localStorageSnapshot();

  @override
  void didUpdateWidget(_StorageSnapshot old) {
    super.didUpdateWidget(old);
    if (old.revision != widget.revision) _future = _localStorageSnapshot();
  }

  @override
  Widget build(BuildContext context) =>
      FutureBuilder(future: _future, builder: widget.builder);
}

/// Honest, inspectable sync state. The BLE layer does not expose a reliable
/// percentage because the strap can stream live and historical records on the
/// same connection, so this screen reports observable milestones instead.
class SyncDetailsScreen extends StatelessWidget {
  const SyncDetailsScreen({super.key});

  /// The one sentence a person needs before the diagnostic timeline below.
  ///
  /// `connected` and `syncingNow` answer different questions: the former only
  /// means GATT is open; the latter means records have actually reached local
  /// storage. Keeping those states separate is what prevents a stalled Chrome
  /// GATT session from looking like a slow first sync.
  _SyncExplanation _explain({
    required AppState app,
    required bool connected,
    required bool receiving,
    required bool deriving,
    required bool pending,
    required bool bleStale,
  }) {
    // A Shortcuts/button sync owns a definite four-stage workflow. Prefer this
    // over inferred BLE state while it runs: a connected band can otherwise
    // look "complete" while the explicit request is still deriving or writing
    // this morning's Bevel inputs to Apple Health.
    //
    // A fault or a silent link outranks the downloading stage: that stage can
    // legitimately last many minutes, which is exactly how a real problem used
    // to sit behind its spinner.
    final downloading =
        app.manualSyncPhase == ManualSyncPhase.downloading ||
        app.manualSyncPhase == ManualSyncPhase.resuming;
    final blocked =
        downloading &&
        (app.engine.bandStatus.isFault || (connected && bleStale));
    switch (blocked ? ManualSyncPhase.idle : app.manualSyncPhase) {
      case ManualSyncPhase.interrupted:
        return _SyncExplanation(
          title: 'Sync was interrupted',
          body:
              app.lastManualSyncResult?.message ??
              'The band stopped before it handed everything over.',
          next: connected
              ? 'It continues automatically. Tap Sync now to retry sooner.'
              : 'Keep the band close. It continues when the band reconnects.',
          icon: LucideIcons.triangleAlert,
          working: false,
        );
      case ManualSyncPhase.resuming:
        return const _SyncExplanation(
          title: 'Resuming the interrupted sync',
          body: 'Asking the band for the recordings it still holds.',
          next: 'Keep the band close and PicoWhoop open.',
          icon: LucideIcons.download,
          working: true,
        );
      case ManualSyncPhase.connecting:
        return const _SyncExplanation(
          title: 'Connecting to your band',
          body: 'Opening the Bluetooth connection before requesting history.',
          next: 'Keep the band close and PicoWhoop open.',
          icon: LucideIcons.bluetoothSearching,
          working: true,
        );
      case ManualSyncPhase.downloading:
        return const _SyncExplanation(
          title: 'Downloading recordings',
          body: 'PicoWhoop is saving new band data before it confirms receipt.',
          next: 'A large backlog can take a few minutes.',
          icon: LucideIcons.download,
          working: true,
        );
      case ManualSyncPhase.processing:
        return const _SyncExplanation(
          title: 'Calculating sleep and recovery inputs',
          body:
              'Processing the saved recordings into sleep stages, HRV and resting heart rate.',
          next: 'Apple Health is updated immediately after this step.',
          icon: LucideIcons.chartNoAxesCombined,
          working: true,
        );
      case ManualSyncPhase.exporting:
        return const _SyncExplanation(
          title: 'Updating Apple Health',
          body: 'Writing sleep stages, HRV and resting heart rate for Bevel.',
          next: 'Keep PicoWhoop open until this finishes.',
          icon: LucideIcons.heartPulse,
          working: true,
        );
      case ManualSyncPhase.failed:
        return _SyncExplanation(
          title: 'Sync did not finish',
          body:
              app.lastManualSyncResult?.message ?? 'Try reconnecting the band.',
          next: 'Check Bluetooth and try Sync now again.',
          icon: LucideIcons.triangleAlert,
          working: false,
        );
      case ManualSyncPhase.idle:
      case ManualSyncPhase.complete:
        break;
    }
    final status = app.engine.bandStatus;
    final connection = app.device.connection;
    if (status.isFault) {
      return _SyncExplanation(
        title: status.title,
        body: status.reason,
        next: status.fix ?? 'Reconnect the band, then try Sync now again.',
        icon: LucideIcons.triangleAlert,
        working: false,
      );
    }
    if (!connected) {
      final connecting = connection == 'connecting' || app.busy;
      return _SyncExplanation(
        title: connecting
            ? 'Connecting to your WHOOP'
            : 'Not syncing — band disconnected',
        body: connecting
            ? 'Opening the Bluetooth connection. No recording has arrived yet.'
            : 'A paired band is not an active connection. Edge cannot download data until the Bluetooth link is live.',
        next: connecting
            ? 'Keep PicoWhoop open and keep the band close.'
            : kIsWeb
            ? 'Tap Sync now. If Chrome does not show a chooser, use the Chrome window opened by RUN_EDGE.bat.'
            : 'Bring the band close and tap Sync now.',
        icon: connecting
            ? LucideIcons.bluetoothSearching
            : LucideIcons.bluetoothOff,
        working: connecting,
      );
    }
    if (bleStale) {
      return const _SyncExplanation(
        title: 'Connected, but no data is arriving',
        body:
            'The Bluetooth link is open but has stopped delivering notifications. This is a stalled connection, not a slow sync.',
        next:
            'Tap Sync now to reconnect. Keep the official WHOOP app fully closed while testing.',
        icon: LucideIcons.wifiOff,
        working: false,
      );
    }
    // Receiving and analysis are deliberately independent: a derive pass uses
    // the durable snapshot while Bluetooth continues to add newer records.
    // Do not let the download status hide an active (or queued) calculation —
    // that made a working analysis pipeline indistinguishable from one that
    // never started.
    if (receiving && (deriving || pending)) {
      final total = app.deriveProgressTotal;
      final index = app.deriveProgressIndex;
      final progress = total > 0 && index > 0
          ? ' Analysis is on day $index of $total.'
          : ' Analysis will use the recordings already saved.';
      return _SyncExplanation(
        title: 'Downloading and calculating',
        body: 'New recordings are still arriving.$progress',
        next:
            'You can leave this screen open; completed days appear as they are calculated.',
        icon: LucideIcons.chartNoAxesCombined,
        working: true,
      );
    }
    if (receiving) {
      return const _SyncExplanation(
        title: 'Downloading recordings from the band',
        body:
            'Records are reaching local storage now. A large backlog can take several minutes.',
        next:
            'Edge can calculate the recordings already saved while the download continues.',
        icon: LucideIcons.download,
        working: true,
      );
    }
    if (deriving || pending) {
      final total = app.deriveProgressTotal;
      final index = app.deriveProgressIndex;
      final diag = app.deriveDiagnostics;
      final todo = total > 0 ? total : (diag['todo_days'] as int? ?? 0);
      final pct = deriving && todo > 0 && index > 0
          ? ((index / todo) * 100).round().clamp(0, 100)
          : null;
      return _SyncExplanation(
        title: deriving
            ? (pct == null
                  ? 'Calculating sleep, recovery and strain'
                  : 'Calculating saved days — $pct%')
            : 'Data received — calculation queued',
        body: deriving
            ? (todo > 0
                  ? (index > 0
                        ? 'About $pct% through this pass (day $index of $todo). '
                              'Each finished day updates the dashboard.'
                        : 'Lining up $todo day${todo == 1 ? '' : 's'} — '
                              'percent updates as each day completes.')
                  : 'Edge is deriving sleep, recovery, strain and trends from '
                        'the recordings already downloaded.')
            : 'The band data is stored. The calculation will start after the brief settling window.',
        next:
            'Nothing to do — the dashboard refreshes when this step finishes.',
        icon: LucideIcons.chartNoAxesCombined,
        working: true,
      );
    }
    if (app.lastRecordAt == null) {
      return const _SyncExplanation(
        title: 'Connected — waiting for the first recording',
        body:
            'The band is connected, but it has not sent a history record to Edge yet.',
        next:
            'Keep the band nearby for a minute. If this does not change, tap Sync now to start a fresh connection.',
        icon: LucideIcons.clock3,
        working: true,
      );
    }
    return _SyncExplanation(
      title: 'Sync complete',
      body:
          'The latest stored strap recording is from ${_when(app.lastRecordAt)}.',
      next:
          'You can leave the app open for live heart rate, or sync again later for new history.',
      icon: LucideIcons.circleCheck,
      working: false,
    );
  }

  String _when(DateTime? value) {
    if (value == null) return 'Not available yet';
    final local = value.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  String _age(DateTime? value) {
    if (value == null) return 'unknown';
    final seconds = DateTime.now().difference(value).inSeconds;
    if (seconds < 0) return 'clock ahead';
    if (seconds < 60) return '${seconds}s ago';
    final minutes = seconds ~/ 60;
    if (minutes < 60) return '${minutes}m ago';
    return '${minutes ~/ 60}h ago';
  }

  String _diagnostics(AppState app) {
    final device = app.device;
    return [
      'connection=${device.connection}',
      'battery=${device.batteryPct?.round() ?? 'unknown'}',
      'charging=${device.charging == true}',
      'wrist=${device.wristOn == null
          ? 'unknown'
          : device.wristOn!
          ? 'on'
          : 'off'}',
      'last_ble=${app.lastDataAt?.toIso8601String() ?? 'unknown'}',
      'last_record=${app.lastRecordAt?.toIso8601String() ?? 'unknown'}',
      'syncing=${app.syncingNow}',
      'deriving=${app.deriving}',
      'derive_pending=${app.derivePending}',
      'stream=${app.syncSnapshot}',
      'phone_steps_enabled=${app.phoneStepsEnabled}',
      'phone_steps_today=${app.phoneStepsToday}',
      'phone_steps_last_error=${app.phoneStepsLastError ?? 'none'}',
      'events:',
      ...app.logLines.reversed.take(20),
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final device = app.device;
    final status = app.engine.bandStatus;
    // The band sends history in bursts. Keep the transfer marked active
    // between bursts, instead of presenting every normal six-second pause as
    // an idle connection waiting to calculate.
    final receiving = app.syncingNow || app.syncSnapshot['active'] == true;
    final deriving = app.deriving;
    final pending = app.derivePending;
    final stream = app.syncSnapshot;
    final connected = device.connection == 'connected';
    final bleStale =
        connected && isBleStale(app.lastDataAt, now: DateTime.now());
    final explanation = _explain(
      app: app,
      connected: connected,
      receiving: receiving,
      deriving: deriving,
      pending: pending,
      bleStale: bleStale,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Sync details')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Card(
            color: explanation.working
                ? Theme.of(context).colorScheme.primaryContainer
                : null,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(explanation.icon, size: 28),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          explanation.title,
                          style: F.n17,
                        ),
                        const SizedBox(height: 6),
                        Text(explanation.body),
                        const SizedBox(height: 10),
                        Text(
                          'Next: ${explanation.next}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Bluetooth download has no honest total from the band, so that step stays milestone-based. '
            'Once calculation starts, the percentage is real: finished days ÷ days in this pass.',
          ),
          const SizedBox(height: 20),
          _Stage(
            icon: LucideIcons.bluetooth,
            title: 'Bluetooth link',
            detail: '${device.connection} · ${status.title}',
            done: connected,
            active: !connected && device.connection == 'connecting',
          ),
          _Stage(
            icon: LucideIcons.download,
            title: 'Receive and store',
            detail: receiving
                ? 'Records are arriving now'
                : bleStale
                ? 'No BLE notification for ${_age(app.lastDataAt)}'
                : 'Last strap record: ${_when(app.lastRecordAt)}',
            done: app.lastRecordAt != null && !receiving && !bleStale,
            active: receiving,
          ),
          _Stage(
            icon: LucideIcons.activity,
            title: 'Derive metrics',
            detail: deriving
                ? _deriveStageDetail(app)
                : pending
                ? 'Queued to analyse the recordings already saved'
                : 'No derivation currently running',
            done: app.lastRecordAt != null && !deriving && !pending,
            active: deriving || pending,
          ),
          _Stage(
            icon: LucideIcons.heartPulse,
            title: 'Apple Health export',
            detail: app.manualSyncPhase == ManualSyncPhase.exporting
                ? 'Writing sleep stages, HRV and resting heart rate'
                : app.lastManualSyncResult?.succeeded == true
                ? (app.healthSyncEnabled
                      ? 'Updated ${app.lastManualSyncResult!.healthDays} day(s) in the last manual sync'
                      : 'Off — enable Apple Health export to update Bevel')
                : app.healthSyncEnabled
                ? 'Runs after each completed derivation'
                : 'Off',
            done:
                app.lastManualSyncResult?.succeeded == true &&
                app.healthSyncEnabled,
            active: app.manualSyncPhase == ManualSyncPhase.exporting,
          ),
          const SizedBox(height: 16),
          _StorageSnapshot(
            // Re-read when the answer can have changed, not on every BLE frame.
            revision: '${app.insightsRevision.value}|$deriving|$pending|$receiving',
            builder: (context, snap) {
              if (!snap.hasData) {
                return const SizedBox.shrink();
              }
              final data = snap.data!;
              final decoded = (data['decoded_onehz'] as num?)?.toInt() ?? 0;
              final decodedDays = (data['decoded_days'] as num?)?.toInt() ?? 0;
              final derived = (data['derived_days'] as num?)?.toInt() ?? 0;
              final jobs = data['jobs'] as List<dynamic>? ?? const [];
              String gap;
              if (decoded <= 0) {
                gap =
                    'No decoded 1 Hz substrate yet — sleep/strain/recovery need '
                    'that layer, not raw BLE frames alone.';
              } else if (derived <= 0) {
                gap =
                    '$decoded decoded samples across $decodedDays day(s) on '
                    'disk but 0 scored days — '
                    'download worked; scoring has not. Use the button below.';
              } else {
                gap =
                    '$decoded decoded samples across $decodedDays day(s) · '
                    '$derived scored day(s) stored.';
              }
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        kIsWeb
                            ? 'Local database (this browser)'
                            : 'Local database (this device)',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      Text(gap),
                      if (app.captureActive)
                        const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Text(
                            'History capture is active. Analysis uses the '
                            'records already stored and continues as more data '
                            'arrives.',
                            style: F.cap,
                          ),
                        ),
                      if (jobs.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          'Compute jobs: ${jobs.map((j) {
                            final m = j as Map;
                            return '${m['type']}/${m['state']}';
                          }).join(', ')}',
                          style: F.cap,
                        ),
                      ],
                      if (decoded > 0) ...[
                        const SizedBox(height: 12),
                        const _ScoreSavedDataPanel(),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Live data stream',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'These are live counters from the WHOOP transfer — they '
                    'change only when the band actually sends data.',
                    style: F.cap,
                  ),
                  const SizedBox(height: 12),
                  _StreamRow(
                    'History transfer',
                    stream['active'] == true ? 'active' : 'idle',
                  ),
                  _StreamRow(
                    'Frames waiting to decode',
                    '${stream['queued_frames'] ?? 0}',
                  ),
                  _StreamRow(
                    'Records seen from WHOOP',
                    '${stream['records_seen'] ?? 0}',
                  ),
                  _StreamRow(
                    'Batches safely stored',
                    '${stream['batches_acked'] ?? 0}',
                  ),
                  _StreamRow(
                    'Records buffered for next save',
                    '${stream['buffered_records'] ?? 0}',
                  ),
                  _StreamRow(
                    'History requests / completed',
                    '${stream['history_requests'] ?? 0} / ${stream['history_completions'] ?? 0}',
                  ),
                  _StreamRow('Last BLE packet', _age(app.lastDataAt)),
                  _StreamRow(
                    'Newest stored band record',
                    _when(app.lastRecordAt),
                  ),
                  if (stream['history_stuck'] == true)
                    const Padding(
                      padding: EdgeInsets.only(top: 10),
                      child: Text(
                        'History transfer stopped defensively. The band kept '
                        'its checkpoint; reconnecting is safe.',
                        style: TextStyle(color: Colors.orange),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Diagnostics',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  Text('Last BLE notification: ${_when(app.lastDataAt)}'),
                  Text('BLE activity age: ${_age(app.lastDataAt)}'),
                  Text('Last stored strap record: ${_when(app.lastRecordAt)}'),
                  Text('Stored-record age: ${_age(app.lastRecordAt)}'),
                  Text(
                    'Battery: ${device.batteryPct == null ? 'unknown' : '${device.batteryPct!.round()}%'}',
                  ),
                  Text(
                    'Wrist: ${device.wristOn == null
                        ? 'unknown'
                        : device.wristOn!
                        ? 'on'
                        : 'off'}',
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Step source',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    app.phoneStepsEnabled
                        ? 'Phone pedometer enabled · ${app.phoneStepsToday} today'
                        : 'Phone pedometer is off',
                  ),
                  if (app.phoneStepsLastSyncedDays case final days?)
                    Text(
                      'Phone coverage synced: $days day${days == 1 ? '' : 's'}',
                    ),
                  if (app.phoneStepsLastTotal case final total?)
                    Text('Phone steps imported: $total'),
                  if (app.phoneStepsLastError case final error?)
                    Text(
                      'Phone-step sync error: $error',
                      style: F.cap.copyWith(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  const Text(
                    'WHOOP 4 all-day steps are not claimed unless a validated strap counter is available.',
                    style: F.cap,
                  ),
                ],
              ),
            ),
          ),
          if (app.logLines.isNotEmpty) ...[
            const SizedBox(height: 12),
            Card(
              child: ExpansionTile(
                initiallyExpanded: receiving || bleStale,
                leading: const Icon(LucideIcons.list),
                title: const Text('Live protocol events'),
                subtitle: Text('${app.logLines.length} local events recorded'),
                children: [
                  for (final line in app.logLines.take(12))
                    ListTile(
                      dense: true,
                      title: Text(line, style: F.cap),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: _diagnostics(app)));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Diagnostics copied locally')),
                );
              }
            },
            icon: const Icon(LucideIcons.copy),
            label: const Text('Copy diagnostics'),
          ),
          if (status.isFault) ...[
            const SizedBox(height: 12),
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      status.title,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Text(status.reason),
                    if (status.fix case final fix?) ...[
                      const SizedBox(height: 6),
                      Text('Next: $fix'),
                    ],
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: receiving ? null : app.syncNow,
            icon: const Icon(LucideIcons.refreshCw),
            label: Text(receiving ? 'Syncing…' : 'Sync now'),
          ),
        ],
      ),
    );
  }
}

class _Stage extends StatelessWidget {
  const _Stage({
    required this.icon,
    required this.title,
    required this.detail,
    required this.done,
    required this.active,
  });

  final IconData icon;
  final String title;
  final String detail;
  final bool done;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final color = done
        ? Colors.green
        : active
        ? Theme.of(context).colorScheme.primary
        : Theme.of(context).disabledColor;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(done ? LucideIcons.circleCheck : icon, color: color),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(detail),
      trailing: active
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : null,
    );
  }
}

class _StreamRow extends StatelessWidget {
  const _StreamRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 12),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
      ],
    ),
  );
}

/// Runs the same scoring pass as Settings → Score saved data → Re-analyze.
class _ScoreSavedDataPanel extends StatefulWidget {
  const _ScoreSavedDataPanel();

  @override
  State<_ScoreSavedDataPanel> createState() => _ScoreSavedDataPanelState();
}

class _ScoreSavedDataPanelState extends State<_ScoreSavedDataPanel> {
  bool _busy = false;
  String? _result;

  Future<void> _run(AppState app, {bool full = false}) async {
    if (_busy || app.reanalyzing) return;
    setState(() {
      _busy = true;
      _result = null;
    });
    try {
      if (full) {
        final n = await app.reanalyzeAll();
        if (mounted) {
          setState(() => _result = 'Re-analyzed $n day${n == 1 ? '' : 's'}.');
        }
      } else {
        final msg = await app.forceScoreSavedData();
        if (mounted) setState(() => _result = msg);
      }
    } catch (e) {
      if (mounted) setState(() => _result = 'Failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final progress = app.reanalyzeProgress;
    final busy = _busy || app.reanalyzing || app.deriving;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          onPressed: busy ? null : () => _run(app),
          icon: busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(LucideIcons.play, size: 18),
          label: Text(busy ? 'Scoring…' : 'Score saved data now'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: busy ? null : () => _run(app, full: true),
          child: const Text('Full re-analyze (every stored day)'),
        ),
        if (progress.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(progress, style: F.cap),
          ),
        if (_result != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_result!, style: F.cap),
          ),
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'Settings path: Home ⚙ → Score saved data → Re-analyze everything.',
            style: F.over,
          ),
        ),
      ],
    );
  }
}

class _SyncExplanation {
  const _SyncExplanation({
    required this.title,
    required this.body,
    required this.next,
    required this.icon,
    required this.working,
  });

  final String title;
  final String body;
  final String next;
  final IconData icon;
  final bool working;
}
