import 'dart:io';
import 'dart:typed_data';

Stream<List<int>> _chunks(Uint8List bytes) async* {
  for (var i = 0; i < bytes.length; i += 16384) {
    yield Uint8List.sublistView(bytes, i, (i + 16384).clamp(0, bytes.length));
  }
}

Stream<List<int>> unzipPart(Uint8List bytes) =>
    _chunks(bytes).transform(ZLibDecoder(raw: true));
