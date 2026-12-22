import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

Future<Uint8List?> browserDigest(Uint8List bytes) async {
  if (!web.window.isSecureContext) return null;
  try {
    final result = await web.window.crypto.subtle
        .digest('SHA-256'.toJS, bytes.toJS)
        .toDart;
    return (result as JSArrayBuffer).toDart.asUint8List();
  } catch (_) {
    // Embedded browsers can restrict Web Crypto. Fall back to Dart SHA-256.
    return null;
  }
}
