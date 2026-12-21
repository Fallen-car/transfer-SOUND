import 'dart:math' as math;
import 'dart:typed_data';

enum MfsKMode {
  safe(
    symbolDurationMicros: 20000,
    toneFrequenciesHz: [1500, 1750, 2000, 2250],
    bitsPerSymbol: 2,
  ),
  normal(
    symbolDurationMicros: 2000,
    toneFrequenciesHz: [1500, 2000, 2500, 3000],
    bitsPerSymbol: 2,
  ),
  fast(
    symbolDurationMicros: 1000,
    toneFrequenciesHz: [1000, 2000, 3000, 4000, 5000, 6000, 7000, 8000],
    bitsPerSymbol: 3,
  );

  const MfsKMode({
    required this.symbolDurationMicros,
    required this.toneFrequenciesHz,
    required this.bitsPerSymbol,
  });

  final int symbolDurationMicros;
  final List<int> toneFrequenciesHz;
  final int bitsPerSymbol;

  int samplesPerSymbol(int sampleRate) =>
      (sampleRate * symbolDurationMicros / 1000000).round();

  double rawBitRate(int sampleRate) =>
      bitsPerSymbol * sampleRate / samplesPerSymbol(sampleRate);
}

class MfsKModem {
  const MfsKModem();

  static const int defaultSampleRate = 48000;
  static const int maxSyncSearchSeconds = 2;
  static const int maxClockDriftPpm = 2500;
  static const int _timingPilotInterval = 64;
  static const List<int> _preamble = [
    0,
    1,
    2,
    3,
    0,
    1,
    2,
    3,
    0,
    1,
    2,
    3,
    0,
    1,
    2,
    3,
  ];
  static const List<int> _sync = [3, 1, 0, 2, 2, 0, 1, 3];
  static const List<int> _timingPilot = [2, 0, 3, 1];
  static const List<int> _training = [..._preamble, ..._sync];

  Float32List modulate(
    List<int> bytes,
    MfsKMode mode, {
    int sampleRate = defaultSampleRate,
    double amplitude = 0.75,
  }) {
    _validateSampleRate(sampleRate);
    if (!amplitude.isFinite || amplitude <= 0 || amplitude > 1) {
      throw RangeError.range(amplitude, 0, 1, 'amplitude');
    }
    for (final byte in bytes) {
      if (byte < 0 || byte > 0xFF) {
        throw RangeError.range(byte, 0, 0xFF, 'byte');
      }
    }

    final dataSymbols = _encodeSymbols(bytes, mode.bitsPerSymbol);
    final symbols = <int>[..._training];
    for (
      var offset = 0;
      offset < dataSymbols.length;
      offset += _timingPilotInterval
    ) {
      final end = math.min(offset + _timingPilotInterval, dataSymbols.length);
      symbols.addAll(dataSymbols.sublist(offset, end));
      if (end < dataSymbols.length) symbols.addAll(_timingPilot);
    }
    final samplesPerSymbol = mode.samplesPerSymbol(sampleRate);
    final samples = Float32List((symbols.length + 1) * samplesPerSymbol);
    var phase = 0.0;
    var outputIndex = 0;
    for (final symbol in symbols) {
      final frequency = mode.toneFrequenciesHz[symbol];
      final phaseStep = 2 * math.pi * frequency / sampleRate;
      for (var index = 0; index < samplesPerSymbol; index++) {
        samples[outputIndex++] = amplitude * math.sin(phase);
        phase += phaseStep;
        if (phase >= 2 * math.pi) phase -= 2 * math.pi;
      }
    }
    return samples;
  }

  int waveformSampleCount(
    int byteLength,
    MfsKMode mode, {
    int sampleRate = defaultSampleRate,
  }) {
    _validateSampleRate(sampleRate);
    if (byteLength < 0) {
      throw RangeError.value(byteLength, 'byteLength');
    }
    final dataSymbolCount =
        (byteLength * 8 + mode.bitsPerSymbol - 1) ~/ mode.bitsPerSymbol;
    final pilotCount = dataSymbolCount == 0
        ? 0
        : (dataSymbolCount - 1) ~/ _timingPilotInterval;
    final symbolCount =
        _training.length + dataSymbolCount + pilotCount * _timingPilot.length;
    return (symbolCount + 1) * mode.samplesPerSymbol(sampleRate);
  }

  int minimumTrainingSampleCount(
    MfsKMode mode, {
    int sampleRate = defaultSampleRate,
  }) {
    _validateSampleRate(sampleRate);
    return _training.length * mode.samplesPerSymbol(sampleRate);
  }

  int findTrainingStart(
    List<double> samples,
    MfsKMode mode, {
    int sampleRate = defaultSampleRate,
    int searchStartSample = 0,
    int? searchEndSample,
  }) {
    _validateSampleRate(sampleRate);
    if (searchStartSample < 0) {
      throw RangeError.value(searchStartSample, 'searchStartSample');
    }
    if (searchEndSample != null && searchEndSample <= searchStartSample) {
      throw RangeError.value(searchEndSample, 'searchEndSample');
    }
    return _findSync(
      samples,
      mode,
      sampleRate,
      searchStartSample: searchStartSample,
      searchEndSample: searchEndSample,
    );
  }

  List<int> demodulate(
    List<double> samples,
    MfsKMode mode, {
    required int expectedByteLength,
    int sampleRate = defaultSampleRate,
    int searchStartSample = 0,
    int? searchEndSample,
  }) => demodulateDetailed(
    samples,
    mode,
    expectedByteLength: expectedByteLength,
    sampleRate: sampleRate,
    searchStartSample: searchStartSample,
    searchEndSample: searchEndSample,
  ).bytes.toList();

  MfsKDecodeResult demodulateDetailed(
    List<double> samples,
    MfsKMode mode, {
    required int expectedByteLength,
    int sampleRate = defaultSampleRate,
    int searchStartSample = 0,
    int? searchEndSample,
  }) {
    _validateSampleRate(sampleRate);
    if (expectedByteLength < 0) {
      throw RangeError.value(expectedByteLength, 'expectedByteLength');
    }
    if (searchStartSample < 0) {
      throw RangeError.value(searchStartSample, 'searchStartSample');
    }
    if (searchEndSample != null && searchEndSample <= searchStartSample) {
      throw RangeError.value(searchEndSample, 'searchEndSample');
    }
    final samplesPerSymbol = mode.samplesPerSymbol(sampleRate);
    final dataSymbolCount =
        (expectedByteLength * 8 + mode.bitsPerSymbol - 1) ~/ mode.bitsPerSymbol;
    final pilotCount = dataSymbolCount == 0
        ? 0
        : (dataSymbolCount - 1) ~/ _timingPilotInterval;
    final requiredSymbols =
        _training.length + dataSymbolCount + pilotCount * _timingPilot.length;
    final requiredSamples = requiredSymbols * samplesPerSymbol;
    final driftTolerance = (requiredSamples * maxClockDriftPpm / 1000000)
        .ceil();
    final minimumRequiredSamples = requiredSamples - driftTolerance;
    if (samples.length < minimumRequiredSamples) {
      throw const FormatException('Audio frame is truncated');
    }
    final syncStart = _findSync(
      samples,
      mode,
      sampleRate,
      searchStartSample: searchStartSample,
      searchEndSample: searchEndSample,
    );
    if (samples.length < syncStart + minimumRequiredSamples) {
      throw const FormatException('Audio frame after sync is truncated');
    }
    var dataStart = syncStart + _training.length * samplesPerSymbol;
    final decoded = List<int>.filled(expectedByteLength, 0);
    final symbolSnrEstimates = <double>[];
    var decodedSymbols = 0;
    while (decodedSymbols < dataSymbolCount) {
      final blockLength = math.min(
        _timingPilotInterval,
        dataSymbolCount - decodedSymbols,
      );
      for (var blockIndex = 0; blockIndex < blockLength; blockIndex++) {
        final symbolIndex = decodedSymbols + blockIndex;
        final symbolStart = dataStart + blockIndex * samplesPerSymbol;
        final powers = _tonePowers(
          samples,
          symbolStart,
          samplesPerSymbol,
          mode.toneFrequenciesHz,
          sampleRate,
        );
        final symbol = _strongestTone(powers);
        if (symbol < 0) {
          throw FormatException(
            'No valid MFSK tone detected at symbol $symbolIndex, '
            'sample $symbolStart '
            'of ${samples.length}',
          );
        }
        symbolSnrEstimates.add(
          _estimateSnrDb(powers, symbol, mode, samplesPerSymbol),
        );
        for (var bit = 0; bit < mode.bitsPerSymbol; bit++) {
          final bitIndex = symbolIndex * mode.bitsPerSymbol + bit;
          if (bitIndex >= expectedByteLength * 8) break;
          final bitValue = (symbol >> (mode.bitsPerSymbol - 1 - bit)) & 1;
          decoded[bitIndex ~/ 8] |= bitValue << (7 - bitIndex % 8);
        }
      }
      decodedSymbols += blockLength;
      dataStart += blockLength * samplesPerSymbol;
      if (decodedSymbols < dataSymbolCount) {
        final pilotStart = _findTimingPilot(
          samples,
          dataStart,
          samplesPerSymbol,
          mode.toneFrequenciesHz,
          sampleRate,
        );
        dataStart = pilotStart + _timingPilot.length * samplesPerSymbol;
      }
    }
    return MfsKDecodeResult(
      bytes: decoded,
      trainingStartSample: syncStart,
      samplesConsumed: dataStart,
      estimatedSnrDb: symbolSnrEstimates.isEmpty
          ? null
          : symbolSnrEstimates.reduce((sum, value) => sum + value) /
                symbolSnrEstimates.length,
    );
  }

  int _findTimingPilot(
    List<double> samples,
    int expectedStart,
    int samplesPerSymbol,
    List<int> frequencies,
    int sampleRate,
  ) {
    final tolerance =
        (samplesPerSymbol * _timingPilotInterval * 0.005).ceil() + 2;
    final start = math.max(0, expectedStart - tolerance);
    final end = math.min(
      samples.length - _timingPilot.length * samplesPerSymbol,
      expectedStart + tolerance,
    );
    var bestStart = -1;
    var bestScore = double.negativeInfinity;
    for (var offset = start; offset <= end; offset++) {
      final score = _trainingScore(
        samples,
        offset,
        samplesPerSymbol,
        frequencies,
        sampleRate,
        _timingPilot,
      );
      if (score > bestScore) {
        bestScore = score;
        bestStart = offset;
      }
    }
    if (bestStart < 0) {
      throw const FormatException('MFSK timing pilot not found');
    }
    return bestStart;
  }

  int _findSync(
    List<double> samples,
    MfsKMode mode,
    int sampleRate, {
    int searchStartSample = 0,
    int? searchEndSample,
  }) {
    final samplesPerSymbol = mode.samplesPerSymbol(sampleRate);
    final syncSamples = _training.length * samplesPerSymbol;
    final lastOffset = math.min(
      math.min(
        samples.length - syncSamples,
        searchStartSample + sampleRate * maxSyncSearchSeconds,
      ),
      (searchEndSample ?? samples.length) - 1,
    );
    if (searchStartSample > lastOffset) {
      throw const FormatException('Audio is too short to contain a sync word');
    }
    final step = math.max(1, samplesPerSymbol ~/ 16);
    for (
      var coarseOffset = searchStartSample;
      coarseOffset <= lastOffset;
      coarseOffset += step
    ) {
      if (!_matchesPrefix(
        samples,
        coarseOffset,
        samplesPerSymbol,
        mode.toneFrequenciesHz,
        sampleRate,
      )) {
        continue;
      }
      final start = math.max(searchStartSample, coarseOffset - step);
      final end = math.min(lastOffset, coarseOffset + step);
      for (var offset = start; offset <= end; offset++) {
        if (_matchesTraining(
          samples,
          offset,
          samplesPerSymbol,
          mode.toneFrequenciesHz,
          sampleRate,
        )) {
          return offset;
        }
      }
    }
    throw const FormatException('MFSK preamble/sync not found');
  }

  bool _matchesPrefix(
    List<double> samples,
    int start,
    int samplesPerSymbol,
    List<int> frequencies,
    int sampleRate,
  ) {
    for (var symbol = 0; symbol < 4; symbol++) {
      final detected = _detectTone(
        samples,
        start + symbol * samplesPerSymbol,
        samplesPerSymbol,
        frequencies,
        sampleRate,
      );
      if (detected != _training[symbol]) return false;
    }
    return true;
  }

  bool _matchesTraining(
    List<double> samples,
    int start,
    int samplesPerSymbol,
    List<int> frequencies,
    int sampleRate,
  ) {
    for (var symbol = 0; symbol < _training.length; symbol++) {
      final detected = _detectTone(
        samples,
        start + symbol * samplesPerSymbol,
        samplesPerSymbol,
        frequencies,
        sampleRate,
      );
      if (detected != _training[symbol]) return false;
    }
    return true;
  }

  static int _detectTone(
    List<double> samples,
    int start,
    int length,
    List<int> frequencies,
    int sampleRate,
  ) {
    if (start < 0 || start + length > samples.length) return -1;
    final powers = _tonePowers(samples, start, length, frequencies, sampleRate);
    return _strongestTone(powers);
  }

  static int _strongestTone(List<double> powers) {
    var bestTone = -1;
    var bestPower = 0.0;
    for (var tone = 0; tone < powers.length; tone++) {
      final power = powers[tone];
      if (power > bestPower) {
        bestPower = power;
        bestTone = tone;
      }
    }
    return bestTone;
  }

  static double _estimateSnrDb(
    List<double> powers,
    int selectedTone,
    MfsKMode mode,
    int samplesPerSymbol,
  ) {
    final offTonePowers = <double>[];
    for (var tone = 0; tone < powers.length; tone++) {
      if (tone != selectedTone) offTonePowers.add(powers[tone]);
    }
    // At 1 ms, adjacent tone bins overlap; use the quietest off-tone bin.
    final noisePower = powers.length >= 8
        ? offTonePowers.reduce(math.min)
        : offTonePowers.reduce((sum, power) => sum + power) /
              math.max(1, offTonePowers.length);
    final signalPower = math.max(0, powers[selectedTone] - noisePower);
    if (signalPower == 0) return -30;
    if (noisePower == 0) return 60;
    final rawSnrDb = 10 * math.log(signalPower / noisePower) / math.ln10;
    if (mode == MfsKMode.fast) {
      // Calibrate the 1 ms 8-tone bin ratio against the synthetic SNR target.
      return (rawSnrDb - 24.5).clamp(-30.0, 60.0).toDouble();
    }
    final processingGainDb = 10 * math.log(samplesPerSymbol / 2) / math.ln10;
    return (rawSnrDb - processingGainDb).clamp(-30.0, 60.0).toDouble();
  }

  static List<double> _tonePowers(
    List<double> samples,
    int start,
    int length,
    List<int> frequencies,
    int sampleRate,
  ) {
    if (start < 0 || start + length > samples.length) {
      return List<double>.filled(frequencies.length, 0);
    }
    return [
      for (final frequency in frequencies)
        _goertzelPower(samples, start, length, frequency, sampleRate),
    ];
  }

  static double _goertzelPower(
    List<double> samples,
    int start,
    int length,
    int frequency,
    int sampleRate,
  ) {
    final omega = 2 * math.pi * frequency / sampleRate;
    final coefficient = 2 * math.cos(omega);
    var previous = 0.0;
    var previousPrevious = 0.0;
    for (var index = start; index < start + length; index++) {
      final current =
          samples[index] + coefficient * previous - previousPrevious;
      previousPrevious = previous;
      previous = current;
    }
    final power =
        previous * previous +
        previousPrevious * previousPrevious -
        coefficient * previous * previousPrevious;
    return power;
  }

  static double _trainingScore(
    List<double> samples,
    int start,
    int samplesPerSymbol,
    List<int> frequencies,
    int sampleRate,
    List<int> sequence,
  ) {
    var score = 0.0;
    for (var index = 0; index < sequence.length; index++) {
      final powers = _tonePowers(
        samples,
        start + index * samplesPerSymbol,
        samplesPerSymbol,
        frequencies,
        sampleRate,
      );
      final totalPower = powers.fold<double>(0, (sum, power) => sum + power);
      if (totalPower == 0) return 0;
      score += powers[sequence[index]] / totalPower;
    }
    return score;
  }

  static List<int> _encodeSymbols(List<int> bytes, int bitsPerSymbol) {
    final symbolCount = (bytes.length * 8 + bitsPerSymbol - 1) ~/ bitsPerSymbol;
    final symbols = List<int>.filled(symbolCount, 0);
    for (var bitIndex = 0; bitIndex < bytes.length * 8; bitIndex++) {
      final bit = (bytes[bitIndex ~/ 8] >> (7 - bitIndex % 8)) & 1;
      final symbolIndex = bitIndex ~/ bitsPerSymbol;
      final shift = bitsPerSymbol - 1 - bitIndex % bitsPerSymbol;
      symbols[symbolIndex] |= bit << shift;
    }
    return symbols;
  }

  static void _validateSampleRate(int sampleRate) {
    if (sampleRate != 44100 && sampleRate != 48000) {
      throw RangeError.value(sampleRate, 'sampleRate', 'Use 44100 or 48000');
    }
  }
}

class MfsKDecodeResult {
  MfsKDecodeResult({
    required List<int> bytes,
    required this.trainingStartSample,
    required this.samplesConsumed,
    required this.estimatedSnrDb,
  }) : bytes = List<int>.unmodifiable(bytes);

  final List<int> bytes;
  final int trainingStartSample;
  final int samplesConsumed;
  final double? estimatedSnrDb;
}
