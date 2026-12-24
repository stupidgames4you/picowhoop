// Raw readings are kept for good. The band erases its copy once a sync is
// acknowledged, so an age-based delete here loses the data everywhere — which
// is what a 3-day retention window used to do.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/derivation_engine.dart';

void main() {
  test('nothing in lib/ deletes raw rows by age', () {
    final aged = RegExp(
      r"(rec_ts|ts_ms|\bts|captured_at)\s*<=?\s*\?",
    );
    const raw = [
      'decoded_onehz',
      'decoded_rr',
      'raw_archive',
      'band_events',
      'samples',
    ];
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      // Comments out, string literals IN: the SQL is what is being checked.
      final code = f
          .readAsLinesSync()
          .where((l) => !l.trimLeft().startsWith('//'))
          .join('\n');
      // One statement at a time: a delete and the predicate it carries.
      for (final m in RegExp(
        r'(\.delete\(|DELETE FROM)[\s\S]*?;',
      ).allMatches(code)) {
        final stmt = m[0]!;
        // A bounded range (one user-chosen day) is a deliberate delete.
        if (stmt.contains('>=')) continue;
        if (raw.any(stmt.contains) && aged.hasMatch(stmt)) {
          offenders.add('${f.path}: $stmt');
        }
      }
    }
    expect(offenders, isEmpty);
  });

  group('dropStalePartials', () {
    const day = 86400;
    const edge = 100 * day;
    const now = edge * 1000;
    List<String> run(Map<String, int> partials) => dropStalePartials(
      pending: const ['old', 'recent'],
      rawMaxByDay: const {'old': edge - 30 * day, 'recent': edge},
      partialComputedAtMs: partials,
      nowMs: now,
    );

    test('a day never examined is always worth deriving, however old', () {
      expect(run(const {}), ['old', 'recent']);
    });

    test('an old partial day waits a week between retries', () {
      expect(run(const {'old': now - day * 1000}), ['recent']);
      expect(run(const {'old': now - 8 * day * 1000}), ['old', 'recent']);
    });

    test('a recent partial day is retried every pass', () {
      expect(run(const {'recent': now}), ['old', 'recent']);
    });
  });
}
