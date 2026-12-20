import 'dart:math' as math;
import 'dart:typed_data';

import '../dsp/mfsk.dart';
import '../protocol/crc.dart';
import '../protocol/frame.dart';
import '../protocol/reed_solomon.dart';

class AudioPacketCodec {
  const AudioPacketCodec({
    this.modem = const MfsKModem(),
    this.fec = const ReedSolomonCodec(),
  });

  static const int _headerLength = 8;
  static const int _maximumFrameLength = SoundFrame.maxPayloadLength + 10;
  static const int _guardMilliseconds = 300;
  static const int _bodySearchMarginMilliseconds = 200;
  static const List<int> _magic = [0x53, 0x4D];
  static const int _version = 1;

  final MfsKModem modem;
  final ReedSolomonCodec fec;

  Float32List encode(
    SoundFrame frame,
    MfsKMode mode, {
    int sampleRate = MfsKModem.defaultSampleRate,
  }) {
    final frameBytes = frame.encode();
    final header = _encodeHeader(frameBytes.length, mode);
    final headerWave = modem.modulate(
      header,
      MfsKMode.safe,
      sampleRate: sampleRate,
    );
    final bodyWave = modem.modulate(
      fec.encode(frameBytes),
      mode,
      sampleRate: sampleRate,
    );
    final guardSamples = sampleRate * _guardMilliseconds ~/ 1000;
    final result = Float32List(
      headerWave.length + guardSamples + bodyWave.length + guardSamples,
    );
    result.setRange(0, headerWave.length, headerWave);
    result.setRange(
      headerWave.length + guardSamples,
      headerWave.length + guardSamples + bodyWave.length,
      bodyWave,
    );
    return result;
  }

  SoundFrame decode(
    List<double> samples, {
    int sampleRate = MfsKModem.defaultSampleRate,
  }) {
    final headerResult = modem.demodulateDetailed(
      samples,
      MfsKMode.safe,
      expectedByteLength: _headerLength,
      sampleRate: sampleRate,
    );
    final header = headerResult.bytes;
    final frameLength = _decodeHeader(header);
    final mode = MfsKMode.values[header[3]];
    final codewordCount =
        (frameLength + ReedSolomonCodec.dataSymbols - 1) ~/
        ReedSolomonCodec.dataSymbols;
    final encodedLength = codewordCount * ReedSolomonCodec.codewordSymbols;
    final guardSamples = sampleRate * _guardMilliseconds ~/ 1000;
    final searchMargin = sampleRate * _bodySearchMarginMilliseconds ~/ 1000;
    final headerWaveLength = modem
        .modulate(header, MfsKMode.safe, sampleRate: sampleRate)
        .length;
    final expectedBodyStart =
        headerResult.trainingStartSample + headerWaveLength + guardSamples;
    final bodySearchStart = math.max(0, expectedBodyStart - searchMargin);
    final encodedFrame = modem.demodulate(
      samples,
      mode,
      expectedByteLength: encodedLength,
      sampleRate: sampleRate,
      searchStartSample: bodySearchStart,
    );
    final frameBytes = fec.decode(encodedFrame, originalLength: frameLength);
    return SoundFrame.decode(frameBytes);
  }

  List<int> _encodeHeader(int frameLength, MfsKMode mode) {
    if (frameLength < 10 || frameLength > _maximumFrameLength) {
      throw RangeError.range(
        frameLength,
        10,
        _maximumFrameLength,
        'frameLength',
      );
    }
    final header = [
      ..._magic,
      _version,
      mode.index,
      frameLength >> 8,
      frameLength & 0xFF,
    ];
    final checksum = Crc.crc16Ccitt(header);
    return [...header, checksum >> 8, checksum & 0xFF];
  }

  int _decodeHeader(List<int> header) {
    if (header.length != _headerLength ||
        header[0] != _magic[0] ||
        header[1] != _magic[1]) {
      throw const FormatException('Invalid audio packet header');
    }
    if (header[2] != _version) {
      throw FormatException('Unsupported audio packet version: ${header[2]}');
    }
    if (header[3] >= MfsKMode.values.length) {
      throw const FormatException('Invalid audio packet mode');
    }
    final expectedChecksum = (header[6] << 8) | header[7];
    if (Crc.crc16Ccitt(header.sublist(0, 6)) != expectedChecksum) {
      throw const FormatException('Audio packet header CRC-16 mismatch');
    }
    final frameLength = (header[4] << 8) | header[5];
    if (frameLength < 10 || frameLength > _maximumFrameLength) {
      throw const FormatException('Invalid audio packet frame length');
    }
    return frameLength;
  }
}
