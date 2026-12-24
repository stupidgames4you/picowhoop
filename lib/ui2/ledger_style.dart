// Ledger shell typography — editorial / instrument (NOOP [LedgerFont] parity).

import 'package:flutter/material.dart';

import 'theme.dart';

abstract final class LedgerF {
  static const _serif = 'Georgia';
  static const _serifFb = ['Times New Roman', 'Libertinus Serif', 'serif'];
  static const _tab = [FontFeature.tabularFigures()];

  static TextStyle masthead(TextStyle base) => base.copyWith(
        fontFamily: _serif,
        fontFamilyFallback: _serifFb,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      );

  static TextStyle greeting(TextStyle base) => base.copyWith(
        fontFamily: _serif,
        fontFamilyFallback: _serifFb,
        fontWeight: FontWeight.w400,
        letterSpacing: -.2,
      );

  static TextStyle sectionTitle(TextStyle base) => base.copyWith(
        fontFamily: _serif,
        fontFamilyFallback: _serifFb,
        fontWeight: FontWeight.w600,
        letterSpacing: -.15,
      );

  static TextStyle kicker(TextStyle base) => base.copyWith(
        fontFamily: _serif,
        fontFamilyFallback: _serifFb,
        fontWeight: FontWeight.w600,
        letterSpacing: 1.2,
      );

  static TextStyle score(TextStyle base) => base.copyWith(fontFeatures: _tab);

  static TextStyle score36(Color color) =>
      score(F.n34.copyWith(color: color, fontWeight: FontWeight.w500));
}
