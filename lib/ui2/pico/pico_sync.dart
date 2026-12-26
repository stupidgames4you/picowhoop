import 'package:flutter/material.dart';
import '../../health/health_export.dart';
import '../../state/app_state.dart';
import '../revision.dart';
import '../profile/devices.dart' show RePair;
import '../screens/home_screen.dart';
import '../screens/sync_details.dart';
import '../theme.dart';
import 'pico_data.dart';
import 'pico_load.dart';
import 'pico_parts.dart';
import 'pico_progress.dart';

String syncHeadline(AppState? a, {PicoData? data}) {
  if (a?.refreshing == true) return 'Updating';
  if (a == null || !a.isPaired) return 'Connect your band to sync.';
  if (a.engine.bandStatus.isFault) return a.engine.bandStatus.reason;
  switch (a.manualSyncPhase) {
    case ManualSyncPhase.connecting:
    case ManualSyncPhase.downloading:
    case ManualSyncPhase.resuming:
    case ManualSyncPhase.processing:
    case ManualSyncPhase.exporting:
      return 'Updating';
    case ManualSyncPhase.failed:
    case ManualSyncPhase.interrupted:
      return a.lastManualSyncResult?.message ??
          'Sync did not finish. Try again.';
    case ManualSyncPhase.complete:
      return a.lastManualSyncResult?.healthOk == false
          ? 'Synced, but Apple Health did not take everything. It will try again.'
          : 'Sync finished.';
    case ManualSyncPhase.idle:
      if (!a.isConnected) return 'Bring your band close to sync.';
      if (data?.hasNight == true &&
          (!a.healthSyncEnabled || data?.sentAt != null)) {
        return 'Everything is up to date.';
      }
      return 'Your band is connected.';
  }
}

class PicoSync extends StatefulWidget {
  final PicoData? data;
  const PicoSync({super.key, this.data});
  @override
  State<PicoSync> createState() => _PicoSyncState();
}

class _PicoSyncState extends State<PicoSync>
    with RevisionReload<PicoSync>, PicoLoad<PicoSync> {
  @override
  bool get revisionReloads => widget.data == null;
  @override
  void initState() {
    super.initState();
    initPico(widget.data);
  }

  @override
  Widget build(BuildContext c) {
    final a = watchAppOf(c), d = data;
    final running =
        a?.syncingNow == true ||
        (a != null &&
            [
              ManualSyncPhase.connecting,
              ManualSyncPhase.downloading,
              ManualSyncPhase.processing,
              ManualSyncPhase.exporting,
              ManualSyncPhase.resuming,
            ].contains(a.manualSyncPhase));
    final working = a?.deriving == true || a?.derivePending == true;
    final connected = a?.isConnected == true;
    final health = a?.healthSyncEnabled == true;
    final stops = <(String, String, bool)>[
      (
        'My WHOOP',
        '${connected ? 'Connected' : 'Not connected'}${a?.device.batteryPct == null ? '' : ', ${a!.device.batteryPct!.round()}%'}',
        connected,
      ),
      (
        'iPhone',
        '${a?.lastRecordAt == null ? 'No recent recording' : 'Last recording ${hhmm(a!.lastRecordAt!)}'}. ${failed
            ? 'Saved data could not be read'
            : loading
            ? 'Checking saved data'
            : d?.hasNight == true
            ? 'Last night is here'
            : 'No data from last night'}',
        !loading && !failed && d?.hasNight == true && !working,
      ),
      (
        'Apple Health',
        failed
            ? 'Saved data could not be read'
            : loading
            ? 'Checking saved data'
            : !health
            ? 'Off'
            : a?.healthState == HealthLinkState.needsPermission
            ? "Access isn't allowed yet"
            : d?.sentAt == null
            ? 'Waiting'
            : 'Sent ${hhmm(d!.sentAt!)}',
        !loading && !failed && d?.sentAt != null && health,
      ),
      (
        'Bevel',
        'Reads Apple Health by itself. PicoWhoop can’t see when it does.',
        false,
      ),
    ];
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: EdgeInsets.fromLTRB(24, picoTop(c), 24, 24),
            decoration: BoxDecoration(
              gradient: Glow.recovery.gradient,
              borderRadius: Glow.rHero,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const PicoTitle('Sync', '', showAction: false),
                Text(
                  syncHeadline(a, data: loading || failed ? null : d),
                  style: Glow.type(22, FontWeight.w700),
                ),
                if (syncProgress(a) case final p?)
                  PicoStatus(PicoState.working, p.line, value: p.value)
                else if (a?.manualSyncPhase == ManualSyncPhase.complete)
                  const PicoStatus(PicoState.done, 'Done')
                else if (a?.manualSyncPhase == ManualSyncPhase.failed ||
                    a?.manualSyncPhase == ManualSyncPhase.interrupted)
                  const PicoStatus(PicoState.failed, 'Not finished'),
                const SizedBox(height: 20),
                PicoButton(
                  a?.isPaired == false
                      ? 'Connect a band'
                      : running
                      ? 'Syncing'
                      : 'Sync now',
                  onTap: running
                      ? null
                      : a?.isPaired == false
                      ? () => go(c, const RePair())
                      : syncOf(c),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(24, 24, 24, picoBottom(c)),
            child: Column(
              children: [
                if (failed) ...[
                  Text("Your saved data couldn't be read.", style: picoBody()),
                  PicoButton('Try again', onTap: loadPico),
                ],
                for (var i = 0; i < stops.length; i++)
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: 28,
                          child: Column(
                            children: [
                              PicoTick(stops[i].$3, size: 28),
                              if (i < stops.length - 1)
                                Expanded(
                                  child: Container(width: 2, color: Glow.line),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 24),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(stops[i].$1, style: picoLabel(Glow.ink)),
                                Text(stops[i].$2, style: picoBody(Glow.mut)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                PicoRow(
                  'What Apple Health gets',
                  onTap: () => go(c, PicoAppleHealth(data: widget.data)),
                ),
                PicoRow(
                  'Connection details',
                  onTap: () => go(c, const SyncDetailsScreen()),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class PicoAppleHealth extends StatefulWidget {
  final PicoData? data;
  const PicoAppleHealth({super.key, this.data});
  @override
  State<PicoAppleHealth> createState() => _PicoAppleHealthState();
}

class _PicoAppleHealthState extends State<PicoAppleHealth>
    with RevisionReload<PicoAppleHealth>, PicoLoad<PicoAppleHealth> {
  @override
  bool get revisionReloads => widget.data == null;
  @override
  void initState() {
    super.initState();
    initPico(widget.data);
  }

  @override
  Widget build(BuildContext c) {
    final a = watchAppOf(c), d = data;
    final on = a?.healthSyncEnabled == true;
    String status(bool has) => !on
        ? 'Off'
        : !has
        ? 'Nothing today'
        : d?.sentAt == null
        ? 'Waiting'
        : 'Sent ${hhmm(d!.sentAt!)}';
    return Scaffold(
      backgroundColor: Glow.bg,
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(24, picoTop(c), 24, 40),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const PicoBack('Apple Health'),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Send to Apple Health',
                    style: picoLabel(Glow.ink),
                  ),
                ),
                Switch(value: on, onChanged: a?.setHealthSync),
              ],
            ),
            if (a != null && a.healthState != HealthLinkState.ready)
              Text(switch (a.healthState) {
                HealthLinkState.needsPermission => "Access isn't allowed yet",
                HealthLinkState.notInstalled =>
                  'The health app is not installed.',
                HealthLinkState.needsUpdate =>
                  'The health app needs an update.',
                HealthLinkState.unsupported =>
                  'Health access is not available on this device.',
                HealthLinkState.unknown =>
                  'Health access has not been checked yet.',
                HealthLinkState.ready => '',
              }, style: picoBody(Glow.mut)),
            if (failed) ...[
              Text("Your saved data couldn't be read.", style: picoBody()),
              PicoButton('Try again', onTap: loadPico),
            ] else if (loading)
              const PicoStatus(PicoState.working, 'Reading your saved data')
            else if (d != null) ...[
              PicoRow(
                'Sleep and awake times',
                value: status(d.sleepMin.value != null),
              ),
              PicoRow('HRV', value: status(d.sendsHrv)),
              PicoRow('Resting heart rate', value: status(d.rhr.value != null)),
              PicoRow('Breathing rate', value: status(d.resp != null)),
              PicoRow('Heart rate', value: status(d.hrToday.isNotEmpty)),
              PicoRow(
                'Active and resting calories',
                value: status(d.calories.value != null),
              ),
              PicoRow('Workouts', value: on ? 'After each workout' : 'Off'),
              const SizedBox(height: 24),
              Text('Stays in PicoWhoop', style: picoLabel(Glow.ink)),
              const PicoRow('Estimated sleep stages'),
              const PicoRow('Skin temp'),
              const PicoRow('Recovery and strain'),
            ],
          ],
        ),
      ),
    );
  }
}
