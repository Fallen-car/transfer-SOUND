import 'dart:async';
import 'dart:math' as math;

import 'audio_adapter.dart';

class AudioCalibrationResult {
  const AudioCalibrationResult({
    required this.frequencyHz,
    required this.rmsDbfs,
    required this.peakDbfs,
    required this.toneDbfs,
    required this.sampleCount,
  });

  final int frequencyHz;
  final double rmsDbfs;
  final double peakDbfs;
  final double toneDbfs;
  final int sampleCount;
}

class AudioCalibration {
  const AudioCalibration(this.audio);

  final AudioAdapter audio;

  Future<AudioCalibrationResult> measure({
    int frequencyHz = 1000,
    Duration duration = const Duration(milliseconds: 500),
  }) async {
    if (frequencyHz < 1000 || frequencyHz > 8000) {
      throw RangeError.range(frequencyHz, 1000, 8000, 'frequencyHz');
    }
    if (duration <= Duration.zero || duration > const Duration(seconds: 5)) {
      throw ArgumentError.value(duration, 'duration');
    }

    final targetSamples =
        audioSampleRate *
        duration.inMicroseconds ~/
        Duration.microsecondsPerSecond;
    final samples = <double>[];
    final captured = Completer<void>();
    await audio.startCapture();
    final subscription = audio.inputSamples.listen(
      (chunk) {
        if (captured.isCompleted) return;
        final remaining = targetSamples - samples.length;
        samples.addAll(chunk.take(remaining));
        if (samples.length >= targetSamples && !captured.isCompleted) {
          captured.complete();
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!captured.isCompleted) captured.completeError(error, stackTrace);
      },
      onDone: () {
        if (!captured.isCompleted) {
          captured.completeError(
            StateError('Audio capture ended before calibration completed'),
          );
        }
      },
    );

    try {
      await audio.playTestTone(frequencyHz: frequencyHz, duration: duration);
      await captured.future.timeout(const Duration(seconds: 3));
    } finally {
      try {
        await subscription.cancel();
      } finally {
        await audio.stopCapture();
      }
    }
    return analyze(samples, frequencyHz: frequencyHz);
  }

  static AudioCalibrationResult analyze(
    List<double> samples, {
    required int frequencyHz,
    int sampleRate = audioSampleRate,
  }) {
    if (samples.isEmpty) {
      throw ArgumentError.value(
        samples,
        'samples',
        'At least one sample required',
      );
    }
    if (sampleRate <= 0) {
      throw RangeError.value(sampleRate, 'sampleRate');
    }
    if (frequencyHz < 1 || frequencyHz >= sampleRate ~/ 2) {
      throw RangeError.range(frequencyHz, 1, sampleRate ~/ 2, 'frequencyHz');
    }

    var sumSquares = 0.0;
    var peak = 0.0;
    var inPhase = 0.0;
    var quadrature = 0.0;
    for (var index = 0; index < samples.length; index++) {
      final sample = samples[index];
      if (!sample.isFinite) {
        throw ArgumentError.value(sample, 'samples[$index]');
      }
      sumSquares += sample * sample;
      peak = math.max(peak, sample.abs());
      final phase = 2 * math.pi * frequencyHz * index / sampleRate;
      inPhase += sample * math.cos(phase);
      quadrature += sample * math.sin(phase);
    }

    final rms = math.sqrt(sumSquares / samples.length);
    final toneAmplitude =
        2 *
        math.sqrt(inPhase * inPhase + quadrature * quadrature) /
        samples.length;
    final toneRms = toneAmplitude / math.sqrt(2);
    return AudioCalibrationResult(
      frequencyHz: frequencyHz,
      rmsDbfs: _dbfs(rms),
      peakDbfs: _dbfs(peak),
      toneDbfs: _dbfs(toneRms),
      sampleCount: samples.length,
    );
  }

  static double _dbfs(double magnitude) =>
      20 * math.log(math.max(magnitude, 1e-6)) / math.ln10;
}
