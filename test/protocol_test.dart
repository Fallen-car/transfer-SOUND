import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sound_modem/protocol/compression.dart';
import 'package:sound_modem/protocol/crc.dart';
import 'package:sound_modem/protocol/frame.dart';
import 'package:sound_modem/protocol/reed_solomon.dart';

void main() {
  group('CRC', () {
    final checkVector = ascii.encode('123456789');

    test('CRC-16/CCITT-FALSE matches the standard check vector', () {
      expect(Crc.crc16Ccitt(checkVector), 0x29B1);
      expect(Crc.crc16Ccitt([]), 0xFFFF);
    });

    test('CRC-32/IEEE matches the standard check vector', () {
      expect(Crc.crc32Ieee(checkVector), 0xCBF43926);
      expect(Crc.crc32Ieee([]), 0);
    });

    test('CRC rejects values outside a byte', () {
      expect(() => Crc.crc16Ccitt([256]), throwsRangeError);
      expect(() => Crc.crc32Ieee([-1]), throwsRangeError);
    });
  });

  group('Frame codec', () {
    test('round-trips an end frame with a maximum sequence number', () {
      final original = SoundFrame(
        type: FrameType.end,
        sequence: 0xFFFF,
        payload: [0, 1, 0x7F, 0xFF],
      );

      final decoded = SoundFrame.decode(original.encode());

      expect(decoded.version, SoundFrame.currentVersion);
      expect(decoded.type, FrameType.end);
      expect(decoded.sequence, 0xFFFF);
      expect(decoded.payload, [0, 1, 0x7F, 0xFF]);
    });

    test(
      'rejects a damaged CRC, bad marker, unsupported version, and length',
      () {
        final encoded = SoundFrame(
          type: FrameType.data,
          sequence: 4,
          payload: [1, 2, 3],
        ).encode();

        final badCrc = List<int>.of(encoded)..[8] ^= 1;
        final badMarker = List<int>.of(encoded)..[0] ^= 1;
        final badVersion = List<int>.of(encoded)..[2] = 2;
        final badLength = List<int>.of(encoded)..[7] = 4;

        expect(() => SoundFrame.decode(badCrc), throwsFormatException);
        expect(() => SoundFrame.decode(badMarker), throwsFormatException);
        expect(() => SoundFrame.decode(badVersion), throwsFormatException);
        expect(() => SoundFrame.decode(badLength), throwsFormatException);
      },
    );

    test('rejects unknown frame types and invalid payloads', () {
      final encoded = SoundFrame(
        type: FrameType.hello,
        sequence: 0,
        payload: const [],
      ).encode();
      final unknownType = List<int>.of(encoded)..[3] = 0xFF;

      expect(() => SoundFrame.decode(unknownType), throwsFormatException);
      expect(
        () => SoundFrame(
          type: FrameType.data,
          sequence: 0,
          payload: List<int>.filled(SoundFrame.maxPayloadLength + 1, 0),
        ),
        throwsRangeError,
      );
      expect(
        () => SoundFrame(type: FrameType.data, sequence: -1, payload: const []),
        throwsRangeError,
      );
    });
  });

  group('Payload compression', () {
    test('uses zlib only when it reduces the payload', () {
      final repeated = List<int>.filled(4096, 0x41);
      final compressed = PayloadCompression.compressIfSmaller(repeated);
      expect(compressed.isCompressed, isTrue);
      expect(PayloadCompression.decompress(compressed), repeated);

      final diverse = List<int>.generate(256, (index) => index);
      final unchanged = PayloadCompression.compressIfSmaller(diverse);
      expect(unchanged.isCompressed, isFalse);
      expect(unchanged.bytes, diverse);
      expect(PayloadCompression.decompress(unchanged), diverse);
    });

    test('rejects a declared output length above the transfer limit', () {
      final result = CompressionResult(
        bytes: const [],
        originalLength: 100 * 1024 + 1,
        isCompressed: false,
      );
      expect(
        () => PayloadCompression.decompress(result),
        throwsFormatException,
      );
    });
  });

  group('Reed-Solomon codec', () {
    const codec = ReedSolomonCodec();

    test('encodes and decodes empty and short inputs', () {
      expect(codec.encode([]), isEmpty);
      expect(codec.decode([], originalLength: 0), isEmpty);
      expect(codec.decodeDetailed([], originalLength: 0).correctedSymbols, 0);
      expect(codec.decodeDetailed([], originalLength: 0).correctedBits, 0);

      final data = [1, 2, 3, 0xFE];
      final encoded = codec.encode(data);
      expect(encoded, hasLength(ReedSolomonCodec.codewordSymbols));
      expect(codec.decode(encoded, originalLength: data.length), data);
      expect(
        codec
            .decodeDetailed(encoded, originalLength: data.length)
            .correctedSymbols,
        0,
      );
      expect(
        codec
            .decodeDetailed(encoded, originalLength: data.length)
            .correctedBits,
        0,
      );
    });

    test('corrects the full error budget in each block', () {
      final data = List<int>.generate(500, (index) => (index * 37 + 19) & 0xFF);
      final encoded = codec.encode(data);
      final blockCount =
          (data.length + ReedSolomonCodec.dataSymbols - 1) ~/
          ReedSolomonCodec.dataSymbols;
      expect(encoded, hasLength(blockCount * ReedSolomonCodec.codewordSymbols));
      var expectedCorrectedBits = 0;
      for (var block = 0; block < blockCount; block++) {
        for (
          var error = 0;
          error < ReedSolomonCodec.maxCorrectableSymbols;
          error++
        ) {
          final position =
              (error * 13 + block * 17) % ReedSolomonCodec.codewordSymbols;
          final index = block * ReedSolomonCodec.codewordSymbols + position;
          final errorMask = error + 1;
          encoded[index] ^= errorMask;
          expectedCorrectedBits += errorMask
              .toRadixString(2)
              .replaceAll('0', '')
              .length;
        }
      }

      final result = codec.decodeDetailed(encoded, originalLength: data.length);
      expect(result.bytes, data);
      expect(
        result.correctedSymbols,
        blockCount * ReedSolomonCodec.maxCorrectableSymbols,
      );
      expect(result.correctedBits, expectedCorrectedBits);
    });

    test('rejects an incorrect encoded length and too many symbol errors', () {
      final data = List<int>.generate(80, (index) => index);
      final encoded = codec.encode(data);
      expect(
        () => codec.decode(encoded.sublist(1), originalLength: data.length),
        throwsFormatException,
      );

      final damaged = List<int>.of(encoded);
      for (
        var index = 0;
        index <= ReedSolomonCodec.maxCorrectableSymbols;
        index++
      ) {
        damaged[index] ^= 0xA7;
      }
      expect(
        () => codec.decode(damaged, originalLength: data.length),
        throwsFormatException,
      );
    });
  });
}
