import 'dart:math';
import 'dart:typed_data';

abstract final class AcousticChannel {
  static Float32List apply(
    List<double> input, {
    required double snrDb,
    double volume = 1,
    int echoDelaySamples = 0,
    double echoGain = 0,
    double clockDriftPpm = 0,
    int leadingSilenceSamples = 0,
    int randomSeed = 1,
  }) {
    _validateFinite(snrDb, 'snrDb');
    if (snrDb < -30 || snrDb > 60) {
      throw RangeError.range(snrDb, -30, 60, 'snrDb');
    }
    if (!volume.isFinite || volume < 0 || volume > 1) {
      throw RangeError.range(volume, 0, 1, 'volume');
    }
    if (echoDelaySamples < 0) {
      throw RangeError.value(echoDelaySamples, 'echoDelaySamples');
    }
    if (!echoGain.isFinite || echoGain < 0 || echoGain > 1) {
      throw RangeError.range(echoGain, 0, 1, 'echoGain');
    }
    if (!clockDriftPpm.isFinite || clockDriftPpm.abs() > 5000) {
      throw RangeError.value(clockDriftPpm, 'clockDriftPpm');
    }
    if (leadingSilenceSamples < 0) {
      throw RangeError.value(leadingSilenceSamples, 'leadingSilenceSamples');
    }

    final driftFactor = 1 + clockDriftPpm / 1000000;
    final drifted = _resample(input, driftFactor);
    final signal = List<double>.generate(drifted.length, (index) {
      var sample = drifted[index] * volume;
      if (echoDelaySamples > 0 && index >= echoDelaySamples) {
        sample += drifted[index - echoDelaySamples] * volume * echoGain;
      }
      return sample;
    });
    final signalPower = signal.isEmpty
        ? 0.0
        : signal.fold<double>(0, (sum, sample) => sum + sample * sample) /
              signal.length;
    final noiseStandardDeviation = signalPower == 0
        ? 0.0
        : sqrt(signalPower / pow(10, snrDb / 10));
    final output = Float32List(leadingSilenceSamples + signal.length);
    final random = Random(randomSeed);
    for (var index = 0; index < output.length; index++) {
      final sourceIndex = index - leadingSilenceSamples;
      final sample = sourceIndex < 0 ? 0.0 : signal[sourceIndex];
      output[index] = (sample + noiseStandardDeviation * _gaussian(random))
          .clamp(-1.0, 1.0);
    }
    return output;
  }

  static List<T> dropPackets<T>(
    List<T> packets, {
    required double lossProbability,
    required int randomSeed,
  }) {
    if (!lossProbability.isFinite ||
        lossProbability < 0 ||
        lossProbability > 1) {
      throw RangeError.range(lossProbability, 0, 1, 'lossProbability');
    }
    final random = Random(randomSeed);
    return [
      for (final packet in packets)
        if (random.nextDouble() >= lossProbability) packet,
    ];
  }

  static List<double> _resample(List<double> samples, double factor) {
    if (samples.isEmpty || factor == 1) return List<double>.of(samples);
    final outputLength = (samples.length * factor).round();
    return List<double>.generate(outputLength, (index) {
      final sourcePosition = index / factor;
      final left = sourcePosition.floor().clamp(0, samples.length - 1);
      final right = (left + 1).clamp(0, samples.length - 1);
      final fraction = sourcePosition - left;
      return samples[left] * (1 - fraction) + samples[right] * fraction;
    });
  }

  static double _gaussian(Random random) {
    final first = random.nextDouble().clamp(1e-12, 1.0);
    final second = random.nextDouble();
    return sqrt(-2 * log(first)) * cos(2 * pi * second);
  }

  static void _validateFinite(double value, String name) {
    if (!value.isFinite) throw ArgumentError.value(value, name);
  }
}
