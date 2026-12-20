import 'dart:io';

class CompressionResult {
  CompressionResult({
    required List<int> bytes,
    required this.originalLength,
    required this.isCompressed,
  }) : bytes = List<int>.unmodifiable(bytes);

  final List<int> bytes;
  final int originalLength;
  final bool isCompressed;
}

abstract final class PayloadCompression {
  static CompressionResult compressIfSmaller(List<int> bytes) {
    final compressed = ZLibCodec().encode(bytes);
    if (compressed.length >= bytes.length) {
      return CompressionResult(
        bytes: bytes,
        originalLength: bytes.length,
        isCompressed: false,
      );
    }
    return CompressionResult(
      bytes: compressed,
      originalLength: bytes.length,
      isCompressed: true,
    );
  }

  static List<int> decompress(
    CompressionResult result, {
    int maxOutputLength = 100 * 1024,
  }) {
    if (maxOutputLength < 0) {
      throw RangeError.value(maxOutputLength, 'maxOutputLength');
    }
    if (result.originalLength < 0 || result.originalLength > maxOutputLength) {
      throw FormatException(
        'Declared uncompressed size exceeds $maxOutputLength bytes',
      );
    }
    final output = result.isCompressed
        ? ZLibCodec().decode(result.bytes)
        : result.bytes;
    if (output.length != result.originalLength) {
      throw FormatException(
        'Uncompressed length mismatch: expected ${result.originalLength}, '
        'got ${output.length}',
      );
    }
    return output;
  }
}
