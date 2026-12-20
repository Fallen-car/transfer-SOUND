import 'dart:math' as math;
import 'dart:typed_data';

class AudioSpectrumAnalyzer {
  const AudioSpectrumAnalyzer();

  static const List<int> frequencyBinsHz = [
    250,
    315,
    400,
    500,
    630,
    800,
    1000,
    1250,
    1600,
    2000,
    2500,
    3150,
    4000,
    5000,
    6300,
    8000,
  ];

  Float64List analyzeDbfs(Float32List samples, {required int sampleRate}) {
    if (sampleRate != 44100 && sampleRate != 48000) {
      throw RangeError.value(sampleRate, 'sampleRate', 'Use 44100 or 48000');
    }
    if (samples.length < 4) {
      return Float64List(frequencyBinsHz.length)
        ..fillRange(0, frequencyBinsHz.length, -120);
    }

    final windowed = Float64List(samples.length);
    var windowSum = 0.0;
    for (var index = 0; index < samples.length; index++) {
      final window =
          0.5 - 0.5 * math.cos(2 * math.pi * index / (samples.length - 1));
      windowed[index] = samples[index] * window;
      windowSum += window;
    }

    return Float64List.fromList([
      for (final frequency in frequencyBinsHz)
        _powerDbfs(windowed, frequency, sampleRate, windowSum),
    ]);
  }

  double _powerDbfs(
    Float64List samples,
    int frequencyHz,
    int sampleRate,
    double windowSum,
  ) {
    final coefficient = 2 * math.cos(2 * math.pi * frequencyHz / sampleRate);
    var previous = 0.0;
    var previousPrevious = 0.0;
    for (final sample in samples) {
      final current = sample + coefficient * previous - previousPrevious;
      previousPrevious = previous;
      previous = current;
    }
    final power =
        previous * previous +
        previousPrevious * previousPrevious -
        coefficient * previous * previousPrevious;
    final rms = math.sqrt(math.max(0, power)) * math.sqrt2 / windowSum;
    return (20 * math.log(math.max(rms, 1e-6)) / math.ln10)
        .clamp(-120.0, 0.0)
        .toDouble();
  }
}
