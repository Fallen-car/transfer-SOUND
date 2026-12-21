import 'dart:math' as math;
import 'dart:typed_data';

import 'audio_packet_codec.dart';
import '../dsp/mfsk.dart';
import '../protocol/frame.dart';

class AudioPacketStreamDecoder {
  AudioPacketStreamDecoder({
    this.codec = const AudioPacketCodec(),
    this.sampleRate = MfsKModem.defaultSampleRate,
    this.maxPacketDuration = const Duration(minutes: 2),
  }) {
    if (sampleRate != 44100 && sampleRate != 48000) {
      throw RangeError.value(sampleRate, 'sampleRate', 'Use 44100 or 48000');
    }
    if (maxPacketDuration <= Duration.zero) {
      throw ArgumentError.value(maxPacketDuration, 'maxPacketDuration');
    }
    _maxPacketSamples =
        sampleRate *
        maxPacketDuration.inMicroseconds ~/
        Duration.microsecondsPerSecond;
    _searchBufferLimit = sampleRate * (MfsKModem.maxSyncSearchSeconds + 2);
  }

  static const _searchStrideMilliseconds = 100;

  final AudioPacketCodec codec;
  final int sampleRate;
  final Duration maxPacketDuration;
  final List<double> _samples = [];
  AudioPacketHeader? _pendingHeader;
  AudioPacketDecodeResult? _pendingDecoded;
  int? _pendingHeaderStart;
  int _nextSearchSample = 0;
  late final int _maxPacketSamples;
  late final int _searchBufferLimit;
  int _rejectedPackets = 0;
  String? _lastError;

  int get bufferedSampleCount => _samples.length;
  int get rejectedPackets => _rejectedPackets;
  String? get lastError => _lastError;

  List<SoundFrame> addSamples(Float32List samples) {
    final packets = addPackets(samples);
    return List<SoundFrame>.unmodifiable(packets.map((packet) => packet.frame));
  }

  List<AudioPacketDecodeResult> addPackets(Float32List samples) {
    if (samples.isEmpty) return const [];
    _samples.addAll(samples);
    final decoded = <AudioPacketDecodeResult>[];

    while (true) {
      final pendingDecoded = _pendingDecoded;
      if (pendingDecoded != null) {
        if (_samples.length < pendingDecoded.samplesConsumed) break;
        decoded.add(pendingDecoded);
        _discard(pendingDecoded.samplesConsumed);
        _pendingDecoded = null;
        continue;
      }

      final header = _pendingHeader ?? _tryDecodeHeader();
      if (header == null) break;
      _pendingHeader = header;
      final requiredSamples = codec.samplesRequiredForBody(header);
      if (requiredSamples - header.trainingStartSample > _maxPacketSamples) {
        _reject(
          FormatException(
            'Audio packet exceeds the $maxPacketDuration stream limit',
          ),
        );
        _discard(header.trainingStartSample + _searchStrideSamples);
        break;
      }
      if (_samples.length < requiredSamples) break;

      try {
        final result = codec.decodeBody(_samples, header);
        if (_samples.length < result.samplesConsumed) {
          _pendingDecoded = result;
          _pendingHeader = null;
          break;
        }
        decoded.add(result);
        _discard(result.samplesConsumed);
        _pendingHeader = null;
      } on FormatException catch (error) {
        _reject(error);
        _discard(header.trainingStartSample + _packetLength(header));
        _pendingHeader = null;
      }
    }
    return List<AudioPacketDecodeResult>.unmodifiable(decoded);
  }

  void reset() {
    clearBufferedSamples();
    _rejectedPackets = 0;
    _lastError = null;
  }

  void clearBufferedSamples() {
    _samples.clear();
    _pendingHeader = null;
    _pendingHeaderStart = null;
    _pendingDecoded = null;
    _nextSearchSample = 0;
  }

  AudioPacketHeader? _tryDecodeHeader() {
    final start = _pendingHeaderStart ?? _findNextHeaderStart();
    if (start == null) return null;
    if (_samples.length <
        start + codec.minimumHeaderSampleCount(sampleRate: sampleRate)) {
      return null;
    }
    try {
      final header = codec.decodeHeader(
        _samples,
        sampleRate: sampleRate,
        searchStartSample: start,
        searchEndSample: start + 1,
      );
      _pendingHeaderStart = null;
      return header;
    } on FormatException catch (error) {
      final message = error.message;
      if (message == 'Audio frame is truncated' ||
          message == 'Audio frame after sync is truncated') {
        return null;
      }
      _reject(error);
      _pendingHeaderStart = null;
      _nextSearchSample = start + 1;
      _trimSearchBuffer();
      return null;
    }
  }

  int? _findNextHeaderStart() {
    final minimumTrainingSamples = codec.modem.minimumTrainingSampleCount(
      MfsKMode.safe,
      sampleRate: sampleRate,
    );
    final lastPossibleStart = _samples.length - minimumTrainingSamples;
    if (lastPossibleStart < _nextSearchSample) {
      _trimSearchBuffer();
      return null;
    }
    try {
      final start = codec.modem.findTrainingStart(
        _samples,
        MfsKMode.safe,
        sampleRate: sampleRate,
        searchStartSample: _nextSearchSample,
        searchEndSample: lastPossibleStart + 1,
      );
      _pendingHeaderStart = start;
      _nextSearchSample = start + 1;
      return start;
    } on FormatException catch (error) {
      if (error.message != 'MFSK preamble/sync not found' &&
          error.message != 'Audio is too short to contain a sync word') {
        _reject(error);
      }
      final overlap = math.max(
        1,
        MfsKMode.safe.samplesPerSymbol(sampleRate) ~/ 16,
      );
      _nextSearchSample = math.max(0, lastPossibleStart - overlap + 1);
      _trimSearchBuffer();
      return null;
    }
  }

  int _packetLength(AudioPacketHeader header) =>
      codec.samplesRequiredForBody(header) - header.trainingStartSample;

  int get _searchStrideSamples =>
      sampleRate * _searchStrideMilliseconds ~/ 1000;

  void _trimSearchBuffer() {
    if (_samples.length <= _searchBufferLimit) return;
    _discard(_samples.length - _searchBufferLimit);
  }

  void _discard(int sampleCount) {
    final count = sampleCount.clamp(0, _samples.length).toInt();
    _samples.removeRange(0, count);
    if (count > 0) {
      _pendingHeader = null;
      _pendingHeaderStart = null;
      _pendingDecoded = null;
      _nextSearchSample = math.max(0, _nextSearchSample - count);
    }
  }

  void _reject(FormatException error) {
    _rejectedPackets++;
    _lastError = error.message.toString();
  }
}
