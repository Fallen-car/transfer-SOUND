import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sound_modem/dsp/audio_spectrum.dart';

void main() {
  const analyzer = AudioSpectrumAnalyzer();

  test('Spectrum estimates the level of a known tone', () {
    const sampleRate = 48000;
    final samples = Float32List.fromList([
      for (var index = 0; index < sampleRate ~/ 10; index++)
        0.5 * math.sin(2 * math.pi * 1000 * index / sampleRate),
    ]);

    final spectrum = analyzer.analyzeDbfs(samples, sampleRate: sampleRate);

    expect(spectrum, hasLength(AudioSpectrumAnalyzer.frequencyBinsHz.length));
    expect(spectrum[6], closeTo(-9.03, 0.25));
    expect(spectrum[6], greaterThan(spectrum[5]));
    expect(spectrum[6], greaterThan(spectrum[7]));
  });

  test(
    'Spectrum reports silence at its floor and rejects unsupported rates',
    () {
      final silent = analyzer.analyzeDbfs(Float32List(3), sampleRate: 48000);
      expect(silent.every((value) => value == -120), isTrue);
      expect(
        () => analyzer.analyzeDbfs(Float32List(8), sampleRate: 22050),
        throwsRangeError,
      );
    },
  );
}
