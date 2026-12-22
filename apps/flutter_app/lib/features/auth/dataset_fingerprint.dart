import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'dataset_fingerprint_stub.dart'
    if (dart.library.js_interop) 'dataset_fingerprint_web.dart';

String _sha256(Uint8List bytes) => sha256.convert(bytes).toString();

Future<String> datasetFingerprint(Uint8List bytes) async {
  final digest = await browserDigest(bytes);
  if (digest != null) return Digest(digest).toString();
  return compute(_sha256, bytes);
}
