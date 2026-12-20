import 'dart:typed_data';

abstract final class Pcm16Codec {
  static Int16List encode(Float32List samples) {
    final output = Int16List(samples.length);
    for (var index = 0; index < samples.length; index++) {
      final sample = samples[index];
      if (!sample.isFinite) {
        throw ArgumentError.value(sample, 'samples[$index]');
      }
      final normalized = sample.clamp(-1.0, 1.0);
      output[index] = normalized < 0
          ? (normalized * 32768).round()
          : (normalized * 32767).round();
    }
    return output;
  }
}

class Pcm16StreamDecoder {
  int? _pendingLowByte;

  Float32List decode(List<int> bytes) {
    for (final byte in bytes) {
      if (byte < 0 || byte > 0xFF) {
        throw RangeError.range(byte, 0, 0xFF, 'byte');
      }
    }

    final sampleCount = (bytes.length + (_pendingLowByte == null ? 0 : 1)) ~/ 2;
    final samples = Float32List(sampleCount);
    var sourceIndex = 0;
    var sampleIndex = 0;
    final pendingLowByte = _pendingLowByte;
    if (pendingLowByte != null && bytes.isNotEmpty) {
      samples[sampleIndex++] = _decodeSample(
        pendingLowByte | (bytes[sourceIndex++] << 8),
      );
      _pendingLowByte = null;
    }
    while (sourceIndex + 1 < bytes.length) {
      final value = bytes[sourceIndex] | (bytes[sourceIndex + 1] << 8);
      samples[sampleIndex++] = _decodeSample(value);
      sourceIndex += 2;
    }
    if (sourceIndex < bytes.length) {
      _pendingLowByte = bytes[sourceIndex];
    }
    if (sampleIndex == samples.length) return samples;
    return Float32List.sublistView(samples, 0, sampleIndex);
  }

  void reset() {
    _pendingLowByte = null;
  }

  double _decodeSample(int value) {
    final signed = value >= 0x8000 ? value - 0x10000 : value;
    return signed / 32768.0;
  }
}
