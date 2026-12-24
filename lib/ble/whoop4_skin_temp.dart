import 'dart:typed_data';

/// Skin temperature from a WHOOP 4 v24 history record: u16 at inner[72].
///
/// The u16 at inner[68], long stored as `skin_temp_raw`, is not a temperature:
/// it follows the ambient-light channel. OpenStrap/protocol's `parseV24Status`
/// identified this field instead. It is probably tenths of a degree Celsius,
/// but no reference thermometer has confirmed the scale, so it is only ever
/// used as a change from the wearer's own nights, never shown in degrees.
///
/// Null for any record that is not this layout: the three control words after
/// the field must carry the slot numbers 0, 1 and 2.
int? whoop4SkinTemp(Uint8List inner) {
  if (inner.length != 96 || inner[0] != 0x2f || inner[1] != 24) return null;
  for (var i = 0; i < 3; i++) {
    if ((inner[74 + 2 * i] & 0x0f) != i) return null;
  }
  final v = inner[72] | (inner[73] << 8);
  return v == 0 ? null : v;
}
