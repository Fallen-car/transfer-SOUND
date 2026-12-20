import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sound_modem/audio/audio_adapter.dart';
import 'package:sound_modem/audio/audio_calibration.dart';
import 'package:sound_modem/audio/pcm16.dart';

void main() {
  test('PCM16 encoding clamps samples and preserves signed endpoints', () {
    final encoded = Pcm16Codec.encode(
      Float32List.fromList([-1, -0.5, 0, 0.5, 1, -1.5, 1.5]),
    );

    expect(encoded, [-32768, -16384, 0, 16384, 32767, -32768, 32767]);
  });

  test('PCM16 encoding rejects non-finite samples', () {
    expect(
      () => Pcm16Codec.encode(Float32List.fromList([double.nan])),
      throwsArgumentError,
    );
    expect(
      () => Pcm16Codec.encode(Float32List.fromList([double.infinity])),
      throwsArgumentError,
    );
  });

  test('PCM16 stream decoder carries an odd trailing byte across chunks', () {
    final decoder = Pcm16StreamDecoder();

    expect(decoder.decode([0]), isEmpty);
    expect(decoder.decode([0x80, 0xFF]), [-1.0]);
    expect(decoder.decode([0x7F]), [32767 / 32768]);
  });

  test('PCM16 stream decoder rejects values outside the byte range', () {
    expect(() => Pcm16StreamDecoder().decode([256]), throwsRangeError);
  });

  test('Calibration measures RMS, peak, and the known tone level', () {
    const amplitude = 0.2;
    final samples = List<double>.generate(
      audioSampleRate,
      (index) =>
          amplitude * math.sin(2 * math.pi * 1000 * index / audioSampleRate),
    );

    final result = AudioCalibration.analyze(samples, frequencyHz: 1000);

    expect(result.sampleCount, audioSampleRate);
    expect(result.rmsDbfs, closeTo(-16.99, 0.02));
    expect(result.peakDbfs, closeTo(-13.98, 0.02));
    expect(result.toneDbfs, closeTo(-16.99, 0.02));
  });

  test('Calibration starts capture, plays a tone, and stops capture', () async {
    final audio = _FakeAudioAdapter();

    final result = await AudioCalibration(
      audio,
    ).measure(duration: const Duration(milliseconds: 100));

    expect(result.frequencyHz, 1000);
    expect(result.sampleCount, 4800);
    expect(result.toneDbfs, closeTo(-23.01, 0.02));
    expect(audio.captureStopped, isTrue);
  });
}

class _FakeAudioAdapter implements AudioAdapter {
  StreamController<Float32List>? _samples;
  bool captureStopped = false;

  @override
  Stream<Float32List> get inputSamples =>
      _samples?.stream ?? const Stream<Float32List>.empty();

  @override
  bool get isCapturing => _samples != null;

  @override
  Future<void> changeOutputDevice(int? outputDeviceId) async {}

  @override
  Future<void> changeInputDevice(String? inputDeviceId) async {}
  @override
  Future<void> dispose() async {}

  @override
  Future<bool> hasMicrophonePermission() async => true;

  @override
  Future<List<AudioInputDevice>> listInputDevices() async => [];

  @override
  Future<List<AudioOutputDevice>> listOutputDevices() async => [];

  @override
  Future<void> playSamples(
    Float32List samples, {
    int sampleRate = 48000,
  }) async {}

  @override
  Future<void> playTestTone({
    int frequencyHz = 1000,
    Duration duration = const Duration(milliseconds: 500),
  }) async {
    final sampleCount =
        audioSampleRate *
        duration.inMicroseconds ~/
        Duration.microsecondsPerSecond;
    _samples!.add(
      Float32List.fromList([
        for (var index = 0; index < sampleCount; index++)
          0.1 * math.sin(2 * math.pi * frequencyHz * index / audioSampleRate),
      ]),
    );
  }

  @override
  Future<void> setOutputVolume(double volume) async {}

  @override
  Future<void> startCapture({String? inputDeviceId}) async {
    captureStopped = false;
    _samples = StreamController<Float32List>.broadcast(sync: true);
  }

  @override
  Future<void> stopCapture() async {
    captureStopped = true;
    await _samples?.close();
    _samples = null;
  }

  @override
  Future<void> stopPlayback() async {}
}
