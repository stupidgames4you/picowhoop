import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/state/app_state.dart';

void main() {
  group('web pairing session', () {
    test('a saved browser id does not reconnect after a page reload', () {
      expect(
        canResumePairedSession(isWeb: true, selectedInThisPage: false),
        isFalse,
      );
    });

    test('the chooser selection connects directly in the same page', () {
      expect(
        canResumePairedSession(isWeb: true, selectedInThisPage: true),
        isTrue,
      );
    });

    test('native platforms still resume their OS-known pairing', () {
      expect(
        canResumePairedSession(isWeb: false, selectedInThisPage: false),
        isTrue,
      );
    });
  });

  group('saved-data startup scoring', () {
    test('browser derives a local backlog that has no day results yet', () {
      expect(
        shouldDeriveSavedDataOnStartup(
          isWeb: true,
          unscoredDays: 14,
          derivedDays: 0,
          legacySampleRows: 0,
        ),
        isTrue,
      );
    });

    test('browser derives the remaining local days, not just an empty index', () {
      expect(
        shouldDeriveSavedDataOnStartup(
          isWeb: true,
          unscoredDays: 13,
          derivedDays: 1,
          legacySampleRows: 0,
        ),
        isTrue,
      );
    });

    test('browser does not recompute fully derived history on reload', () {
      expect(
        shouldDeriveSavedDataOnStartup(
          isWeb: true,
          unscoredDays: 0,
          derivedDays: 14,
          legacySampleRows: 0,
        ),
        isFalse,
      );
    });
  });
}
