import 'dart:js_interop';
import 'dart:typed_data';
import 'package:web/web.dart' as web;

// Use the browser's native streaming decoder and release it on preview cancel.
Stream<List<int>> unzipPart(Uint8List bytes) async* {
  final decoder = web.DecompressionStream('deflate-raw');
  final stream = web.Blob([bytes.toJS].toJS).stream().pipeThrough(
    web.ReadableWritablePair(
      readable: decoder.readable,
      writable: decoder.writable,
    ),
  );
  final reader = web.ReadableStreamDefaultReader(stream);
  try {
    while (true) {
      final chunk = await reader.read().toDart;
      if (chunk.done) break;
      yield (chunk.value as JSUint8Array).toDart;
    }
  } finally {
    await reader.cancel().toDart;
  }
}
