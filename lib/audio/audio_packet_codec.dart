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
  static const int _headerCopies = 3;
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
    final repeatedHeader = Float32List(headerWave.length * _headerCopies);
    for (var copy = 0; copy < _headerCopies; copy++) {
      repeatedHeader.setRange(
        copy * headerWave.length,
        (copy + 1) * headerWave.length,
        headerWave,
      );
    }
    final encoded = fec.encode(frameBytes);
    final interleaved = _interleave(encoded, _codewordCount(frameBytes.length));
    final bodyWave = modem.modulate(interleaved, mode, sampleRate: sampleRate);
    final guardSamples = sampleRate * _guardMilliseconds ~/ 1000;
    final result = Float32List(
      repeatedHeader.length + guardSamples + bodyWave.length + guardSamples,
    );
    result.setRange(0, repeatedHeader.length, repeatedHeader);
    result.setRange(
      repeatedHeader.length + guardSamples,
      repeatedHeader.length + guardSamples + bodyWave.length,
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
    final headerWaveLength = modem.waveformSampleCount(
      _headerLength,
      MfsKMode.safe,
      sampleRate: sampleRate,
    );
    final candidates = <_HeaderCandidate>[];
    for (var copy = 0; copy < _headerCopies; copy++) {
      final copyStart = searchStartSample + copy * headerWaveLength;
      final copyEnd = copy == 0 && searchEndSample != null
          ? searchEndSample
          : copyStart + headerWaveLength;
      try {
        final headerResult = modem.demodulateDetailed(
          samples,
          MfsKMode.safe,
          expectedByteLength: _headerLength,
          sampleRate: sampleRate,
          searchStartSample: copyStart,
          searchEndSample: copyEnd,
        );
        final header = headerResult.bytes;
        final frameLength = _decodeHeader(header);
        candidates.add(
          _HeaderCandidate(
            header: header,
            frameLength: frameLength,
            trainingStartSample:
                headerResult.trainingStartSample - copy * headerWaveLength,
          ),
        );
      } on FormatException {
        continue;
      }
    }
    if (candidates.isEmpty) {
      throw const FormatException('Invalid audio packet header');
    }
    final candidate = _chooseHeaderCandidate(candidates);
    return AudioPacketHeader._(
      mode: MfsKMode.values[candidate.header[3]],
      frameLength: candidate.frameLength,
      trainingStartSample: candidate.trainingStartSample,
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
      MfsKMode.safe.samplesPerSymbol(sampleRate) +
      (_headerCopies - 1) *
          modem.waveformSampleCount(
            _headerLength,
            MfsKMode.safe,
            sampleRate: sampleRate,
          );

  int samplesRequiredForBody(AudioPacketHeader header) {
    final encodedLength = _encodedBodyLength(header.frameLength);
    final guardSamples = header.sampleRate * _guardMilliseconds ~/ 1000;
    final headerWaveLength = modem.waveformSampleCount(
      _headerLength,
      MfsKMode.safe,
      sampleRate: header.sampleRate,
    );
    final repeatedHeaderLength = headerWaveLength * _headerCopies;
    final expectedBodyStart =
        header.trainingStartSample + repeatedHeaderLength + guardSamples;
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
    final repeatedHeaderLength = headerWaveLength * _headerCopies;
    final expectedBodyStart =
        header.trainingStartSample + repeatedHeaderLength + guardSamples;
    final bodySearchStart = math.max(0, expectedBodyStart - searchMargin);
    final encodedFrame = modem.demodulateDetailed(
      samples,
      header.mode,
      expectedByteLength: encodedLength,
      sampleRate: header.sampleRate,
      searchStartSample: bodySearchStart,
    );
    final deinterleaved = _deinterleave(
      encodedFrame.bytes,
      _codewordCount(header.frameLength),
    );
    final fecResult = fec.decodeDetailed(
      deinterleaved,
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
    final codewordCount = _codewordCount(frameLength);
    return codewordCount * ReedSolomonCodec.codewordSymbols;
  }

  int _codewordCount(int frameLength) =>
      (frameLength + ReedSolomonCodec.dataSymbols - 1) ~/
      ReedSolomonCodec.dataSymbols;

  List<int> _interleave(List<int> encoded, int codewordCount) {
    if (codewordCount <= 1) return encoded;
    final interleaved = List<int>.filled(encoded.length, 0);
    for (var index = 0; index < encoded.length; index++) {
      final codeword = index ~/ ReedSolomonCodec.codewordSymbols;
      final position = index % ReedSolomonCodec.codewordSymbols;
      interleaved[position * codewordCount + codeword] = encoded[index];
    }
    return interleaved;
  }

  List<int> _deinterleave(List<int> interleaved, int codewordCount) {
    if (codewordCount <= 1) return interleaved;
    final encoded = List<int>.filled(interleaved.length, 0);
    for (var index = 0; index < interleaved.length; index++) {
      final codeword = index % codewordCount;
      final position = index ~/ codewordCount;
      encoded[codeword * ReedSolomonCodec.codewordSymbols + position] =
          interleaved[index];
    }
    return encoded;
  }

  _HeaderCandidate _chooseHeaderCandidate(List<_HeaderCandidate> candidates) {
    _HeaderCandidate? majority;
    for (final candidate in candidates) {
      var matches = 0;
      for (final other in candidates) {
        if (_sameHeader(candidate.header, other.header)) matches++;
      }
      if (matches >= 2 &&
          (majority == null ||
              candidate.trainingStartSample < majority.trainingStartSample)) {
        majority = candidate;
      }
    }
    if (majority != null) return majority;
    return candidates.reduce(
      (left, right) =>
          left.trainingStartSample < right.trainingStartSample ? left : right,
    );
  }

  bool _sameHeader(List<int> left, List<int> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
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

class _HeaderCandidate {
  const _HeaderCandidate({
    required this.header,
    required this.frameLength,
    required this.trainingStartSample,
  });

  final List<int> header;
  final int frameLength;
  final int trainingStartSample;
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
