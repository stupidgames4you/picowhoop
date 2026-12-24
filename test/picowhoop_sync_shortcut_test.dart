import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/sync/manual_sync_request_gate.dart';

void main() {
  test('Sync PicoWhoop shortcut hands work to the foreground pipeline', () {
    final intent = File('ios/OpenStrapIntents.swift').readAsStringSync();
    final widget = File('lib/widget/widget_service.dart').readAsStringSync();
    final appState = File('lib/state/app_state.dart').readAsStringSync();

    expect(intent, contains('struct SyncPicoWhoopIntent: AppIntent'));
    expect(intent, contains('shortTitle: "Sync PicoWhoop"'));
    expect(intent, contains('pending_sync'));
    expect(widget, contains('consumePendingSync'));
    expect(appState, contains('await WidgetService.consumePendingSync()'));
    expect(appState, contains('ManualSyncPhase.exporting'));
    expect(appState, contains('await healthSyncNow()'));
  });

  test('cold-launch shortcut request waits for pairing initialization', () {
    final gate = ManualSyncRequestGate();
    var starts = 0;

    gate.request(initialized: false, start: () => starts++);
    expect(gate.pending, isTrue);
    expect(starts, 0);

    gate.initializationFinished(() => starts++);
    expect(gate.pending, isFalse);
    expect(starts, 1);

    gate.initializationFinished(() => starts++);
    expect(starts, 1);
  });
}
