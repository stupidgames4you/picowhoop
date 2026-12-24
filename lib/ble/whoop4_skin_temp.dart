import 'dart:typed_data';

/// Skin temperature from a WHOOP 4 v24 history record: u16 at inner[72].
///
/// The u16 at inner[68], long stored as `skin_temp_raw`, is not a temperature:
/// it follows the ambient-light channel. OpenStrap/protocol's `parseV24Status`
/// identified this field instead.
///
/// It is tenths of a degree Celsius. The band's own start-up log names two
/// digital thermometers, a MAX30208 and a TMP103, and the record carries a
/// second reading in whole degrees at inner[15]: over 676 records from two
/// bands (23-35 degrees) the two never differ by more than 1.0. No outside
/// thermometer has been compared, and it is wrist skin under a strap, not body
/// temperature, so it is always labelled an estimate.
///
/// Null for any record that is not this layout: the three control words after
/// the field must carry the slot numbers 0, 1 and 2, and the second
/// thermometer must agree to within 5 degrees.
int? whoop4SkinTemp(Uint8List inner) {
  if (inner.length != 96 || inner[0] != 0x2f || inner[1] != 24) return null;
  for (var i = 0; i < 3; i++) {
    if ((inner[74 + 2 * i] & 0x0f) != i) return null;
  }
  final v = inner[72] | (inner[73] << 8);
  final second = inner[15] | (inner[16] << 8);
  return v == 0 || (v - second).abs() > 50 ? null : v;
}
