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
  static const int _maximumClockDriftPpm = 2500;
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
  }) =>
      decodeBody(samples, decodeHeader(samples, sampleRate: sampleRate)).frame;

  AudioPacketHeader decodeHeader(
    List<double> samples, {
    int sampleRate = MfsKModem.defaultSampleRate,
    int searchStartSample = 0,
    int? searchEndSample,
  }) {
    final headerResult = modem.demodulateDetailed(
      samples,
      MfsKMode.safe,
      expectedByteLength: _headerLength,
      sampleRate: sampleRate,
      searchStartSample: searchStartSample,
      searchEndSample: searchEndSample,
    );
    final header = headerResult.bytes;
    final frameLength = _decodeHeader(header);
    return AudioPacketHeader._(
      mode: MfsKMode.values[header[3]],
      frameLength: frameLength,
      trainingStartSample: headerResult.trainingStartSample,
      sampleRate: sampleRate,
    );
  }

  int minimumHeaderSampleCount({
    int sampleRate = MfsKModem.defaultSampleRate,
  }) =>
      modem.waveformSampleCount(
        _headerLength,
        MfsKMode.safe,
        sampleRate: sampleRate,
      ) -
      MfsKMode.safe.samplesPerSymbol(sampleRate);

  int samplesRequiredForBody(AudioPacketHeader header) {
    final encodedLength = _encodedBodyLength(header.frameLength);
    final guardSamples = header.sampleRate * _guardMilliseconds ~/ 1000;
    final headerWaveLength = modem.waveformSampleCount(
      _headerLength,
      MfsKMode.safe,
      sampleRate: header.sampleRate,
    );
    final expectedBodyStart =
        header.trainingStartSample + headerWaveLength + guardSamples;
    final bodyWaveLength = modem.waveformSampleCount(
      encodedLength,
      header.mode,
      sampleRate: header.sampleRate,
    );
    final driftMargin =
        ((headerWaveLength + guardSamples + bodyWaveLength) *
                _maximumClockDriftPpm /
                1000000)
            .ceil();
    return expectedBodyStart + bodyWaveLength + driftMargin;
  }

  AudioPacketDecodeResult decodeBody(
    List<double> samples,
    AudioPacketHeader header,
  ) {
    final encodedLength = _encodedBodyLength(header.frameLength);
    final guardSamples = header.sampleRate * _guardMilliseconds ~/ 1000;
    final searchMargin =
        header.sampleRate * _bodySearchMarginMilliseconds ~/ 1000;
    final headerWaveLength = modem.waveformSampleCount(
      _headerLength,
      MfsKMode.safe,
      sampleRate: header.sampleRate,
    );
    final expectedBodyStart =
        header.trainingStartSample + headerWaveLength + guardSamples;
    final bodySearchStart = math.max(0, expectedBodyStart - searchMargin);
    final encodedFrame = modem.demodulateDetailed(
      samples,
      header.mode,
      expectedByteLength: encodedLength,
      sampleRate: header.sampleRate,
      searchStartSample: bodySearchStart,
    );
    final fecResult = fec.decodeDetailed(
      encodedFrame.bytes,
      originalLength: header.frameLength,
    );
    return AudioPacketDecodeResult(
      frame: SoundFrame.decode(fecResult.bytes),
      mode: header.mode,
      samplesConsumed: encodedFrame.samplesConsumed + guardSamples,
      correctedSymbols: fecResult.correctedSymbols,
      correctedBits: fecResult.correctedBits,
      encodedBits: encodedFrame.bytes.length * 8,
      estimatedSnrDb: encodedFrame.estimatedSnrDb,
    );
  }

  int _encodedBodyLength(int frameLength) {
    final codewordCount =
        (frameLength + ReedSolomonCodec.dataSymbols - 1) ~/
        ReedSolomonCodec.dataSymbols;
    return codewordCount * ReedSolomonCodec.codewordSymbols;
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

class AudioPacketHeader {
  const AudioPacketHeader._({
    required this.mode,
    required this.frameLength,
    required this.trainingStartSample,
    required this.sampleRate,
  });

  final MfsKMode mode;
  final int frameLength;
  final int trainingStartSample;
  final int sampleRate;
}

class AudioPacketDecodeResult {
  const AudioPacketDecodeResult({
    required this.frame,
    required this.mode,
    required this.samplesConsumed,
    required this.correctedSymbols,
    required this.correctedBits,
    required this.encodedBits,
    required this.estimatedSnrDb,
  });

  final SoundFrame frame;
  final MfsKMode mode;
  final int samplesConsumed;
  final int correctedSymbols;
  final int correctedBits;
  final int encodedBits;
  final double? estimatedSnrDb;

  double get estimatedBer => correctedBits / encodedBits;
}
