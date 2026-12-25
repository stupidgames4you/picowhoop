// The band's own bytes for every history record the app decoded, kept forever.
//
// The band erases a record once it is acknowledged and `decoded_onehz` is
// pruned after a few days, so without this a decoding mistake found later could
// never be corrected: the original would exist nowhere.
//
// One row per chunk of records rather than one per second. Consecutive records
// are nearly identical field by field, so the bytes are laid out by position
// (every record's byte 0, then every record's byte 1, …) before compressing,
// which takes about a third of the space of the plain bytes.
//
// Layout before compression: u32 count, u16 length of each record, then the
// bytes by position. Stored blob: one method byte (0 plain, 1 zlib) + payload.

import 'dart:io' show zlib;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Records per row. Keeps a row far below Android's 2 MB cursor window.
const int kRawHistoryChunk = 4096;

final RegExp _hex = RegExp(r'^(?:[0-9a-fA-F]{2})+$');

/// Whether [hex] is whole bytes that can be packed. Anything else has to be
/// kept as text elsewhere: throwing here would undo the batch it arrived in.
bool isPackableHex(String hex) => _hex.hasMatch(hex);

Uint8List _bytes(String hex) {
  final out = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

/// [digest] identifies the content, so a chunk the band sends twice is one row.
({String digest, Uint8List blob}) encodeRawHistory(List<String> hexes) {
  final recs = [for (final h in hexes) _bytes(h)];
  var total = 4 + 2 * recs.length, longest = 0;
  for (final r in recs) {
    total += r.length;
    if (r.length > longest) longest = r.length;
  }
  final out = Uint8List(total);
  final head = ByteData.sublistView(out)..setUint32(0, recs.length);
  var at = 4;
  for (final r in recs) {
    head.setUint16(at, r.length);
    at += 2;
  }
  for (var k = 0; k < longest; k++) {
    for (final r in recs) {
      if (k < r.length) out[at++] = r[k];
    }
  }
  var method = 1;
  List<int> body;
  try {
    body = zlib.encode(out);
  } on UnsupportedError {
    method = 0; // the browser build has no zlib
    body = out;
  }
  return (
    digest: sha1.convert(out).toString(),
    blob: Uint8List(body.length + 1)
      ..[0] = method
      ..setAll(1, body),
  );
}

/// The records of one stored blob, in the order they arrived, as hex.
List<String> decodeRawHistory(Uint8List blob) {
  final body = Uint8List.sublistView(blob, 1);
  final raw = blob[0] == 1 ? Uint8List.fromList(zlib.decode(body)) : body;
  final head = ByteData.sublistView(raw);
  final n = head.getUint32(0);
  final recs = [
    for (var i = 0; i < n; i++) Uint8List(head.getUint16(4 + 2 * i)),
  ];
  var at = 4 + 2 * n;
  for (var k = 0; at < raw.length; k++) {
    for (final r in recs) {
      if (k < r.length) r[k] = raw[at++];
    }
  }
  return [
    for (final r in recs)
      r.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
  ];
}
