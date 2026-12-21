import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:record/record.dart';

import 'pcm16.dart';

const int audioSampleRate = 48000;

class AudioInputDevice {
  const AudioInputDevice({required this.id, required this.name});

  final String id;
  final String name;
}

class AudioOutputDevice {
  const AudioOutputDevice({
    required this.id,
    required this.name,
    required this.isDefault,
  });

  final int id;
  final String name;
  final bool isDefault;
}

abstract interface class AudioAdapter {
  Stream<Float32List> get inputSamples;

  bool get isCapturing;

  Future<bool> hasMicrophonePermission();

  Future<List<AudioInputDevice>> listInputDevices();

  Future<List<AudioOutputDevice>> listOutputDevices();

  Future<void> changeInputDevice(String? inputDeviceId);

  Future<void> startCapture({String? inputDeviceId});

  Future<void> stopCapture();

  Future<void> changeOutputDevice(int? outputDeviceId);

  Future<void> setOutputVolume(double volume);

  Future<void> playSamples(Float32List samples, {int sampleRate = 48000});

  Future<void> playTestTone({
    int frequencyHz = 1000,
    Duration duration = const Duration(milliseconds: 500),
  });

  Future<void> stopPlayback();

  Future<void> dispose();
}

class PlatformAudioAdapter implements AudioAdapter {
  PlatformAudioAdapter({AudioRecorder? recorder})
    : _recorder = recorder ?? AudioRecorder();

  static const int sampleRate = audioSampleRate;
  static const int _captureChannels = 1;
  static const int _captureBufferSize = 4096;
  static const int _outputBufferSize = 1024;
  static const int _maxOutputBufferBytes = 16 * 1024 * 1024;
  static const int _outputBufferHeadroomBytes = 4096;
  static const Duration _playbackPollInterval = Duration(milliseconds: 10);

  final AudioRecorder _recorder;
  final SoLoud _soloud = SoLoud.instance;
  final Pcm16StreamDecoder _decoder = Pcm16StreamDecoder();
  StreamController<Float32List>? _inputController;
  StreamSubscription<Uint8List>? _inputSubscription;
  AudioSource? _activeSource;
  SoundHandle? _activeHandle;
  bool _ownsOutputEngine = false;
  bool _captureActive = false;
  Future<void> _playbackQueue = Future<void>.value();
  String? _selectedInputDeviceId;

  @override
  Stream<Float32List> get inputSamples =>
      _inputController?.stream ?? const Stream<Float32List>.empty();

  @override
  bool get isCapturing => _captureActive;

  @override
  Future<bool> hasMicrophonePermission() => _recorder.hasPermission();

  @override
  Future<List<AudioInputDevice>> listInputDevices() async {
    final devices = await _recorder.listInputDevices();
    return [
      for (final device in devices)
        AudioInputDevice(id: device.id, name: device.label),
    ];
  }

  @override
  Future<List<AudioOutputDevice>> listOutputDevices() async {
    return [
      for (final device in _soloud.listPlaybackDevices())
        AudioOutputDevice(
          id: device.id,
          name: device.name,
          isDefault: device.isDefault,
        ),
    ];
  }

  @override
  Future<void> changeInputDevice(String? inputDeviceId) async {
    if (inputDeviceId != null) {
      if (!await hasMicrophonePermission()) {
        throw StateError('Microphone permission was denied');
      }
      final devices = await listInputDevices();
      if (!devices.any((device) => device.id == inputDeviceId)) {
        throw ArgumentError.value(inputDeviceId, 'inputDeviceId');
      }
    }
    final wasCapturing = _captureActive;
    if (wasCapturing) await stopCapture();
    _selectedInputDeviceId = inputDeviceId;
    if (wasCapturing) await startCapture(inputDeviceId: inputDeviceId);
  }

  @override
  Future<void> startCapture({String? inputDeviceId}) async {
    if (_captureActive) throw StateError('Audio capture is already active');
    if (!await hasMicrophonePermission()) {
      throw StateError('Microphone permission was denied');
    }

    final selectedDeviceId = inputDeviceId ?? _selectedInputDeviceId;
    final device = selectedDeviceId == null
        ? null
        : InputDevice(id: selectedDeviceId, label: selectedDeviceId);
    final stream = await _recorder.startStream(
      RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: sampleRate,
        numChannels: _captureChannels,
        device: device,
        autoGain: false,
        echoCancel: false,
        noiseSuppress: false,
        streamBufferSize: _captureBufferSize,
      ),
    );
    final controller = StreamController<Float32List>.broadcast();
    _inputController = controller;
    _decoder.reset();
    _captureActive = true;
    _selectedInputDeviceId = selectedDeviceId;
    _inputSubscription = stream.listen(
      (bytes) {
        final samples = _decoder.decode(bytes);
        if (samples.isNotEmpty && !controller.isClosed) {
          controller.add(samples);
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!controller.isClosed) controller.addError(error, stackTrace);
      },
      onDone: () {
        _captureActive = false;
        if (!controller.isClosed) unawaited(controller.close());
      },
    );
  }

  @override
  Future<void> stopCapture() async {
    if (!_captureActive && _inputSubscription == null) return;
    await _recorder.stop();
    await _inputSubscription?.cancel();
    _inputSubscription = null;
    _captureActive = false;
    final controller = _inputController;
    _inputController = null;
    if (controller != null && !controller.isClosed) {
      await controller.close();
    }
    _decoder.reset();
  }

  @override
  Future<void> changeOutputDevice(int? outputDeviceId) async {
    await _ensureOutputEngine();
    PlaybackDevice? device;
    if (outputDeviceId != null) {
      for (final candidate in _soloud.listPlaybackDevices()) {
        if (candidate.id == outputDeviceId) {
          device = candidate;
          break;
        }
      }
    }
    if (outputDeviceId != null && device == null) {
      throw ArgumentError.value(outputDeviceId, 'outputDeviceId');
    }
    _soloud.changeDevice(newDevice: device);
  }

  @override
  Future<void> setOutputVolume(double volume) async {
    if (!volume.isFinite || volume < 0 || volume > 1) {
      throw RangeError.range(volume, 0, 1, 'volume');
    }
    await _ensureOutputEngine();
    _soloud.setGlobalVolume(volume);
  }

  @override
  Future<void> playSamples(
    Float32List samples, {
    int sampleRate = sampleRate,
  }) async {
    if (sampleRate != 44100 && sampleRate != 48000) {
      throw RangeError.value(sampleRate, 'sampleRate', 'Use 44100 or 48000');
    }
    if (samples.isEmpty) return;
    final playback = _playbackQueue.then<void>(
      (_) => _playSamplesOnce(samples, sampleRate),
      onError: (Object error, StackTrace stackTrace) =>
          _playSamplesOnce(samples, sampleRate),
    );
    _playbackQueue = playback.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );
    await playback;
  }

  Future<void> _playSamplesOnce(Float32List samples, int sampleRate) async {
    AudioSource? source;
    try {
      await _ensureOutputEngine();
      final pcm = Pcm16Codec.encode(samples);
      if (pcm.lengthInBytes > _maxOutputBufferBytes) {
        throw RangeError.range(
          pcm.lengthInBytes,
          0,
          _maxOutputBufferBytes,
          'PCM frame size',
        );
      }

      source = _soloud.setBufferStream(
        maxBufferSizeBytes: _maxOutputBufferBytes + _outputBufferHeadroomBytes,
        bufferingType: BufferingType.released,
        bufferingTimeNeeds: 0.1,
        sampleRate: sampleRate,
        channels: Channels.mono,
        format: BufferType.s16le,
      );
      _activeSource = source;
      _soloud.addAudioDataStream(
        source,
        pcm.buffer.asUint8List(pcm.offsetInBytes, pcm.lengthInBytes),
      );
      _soloud.setDataIsEnded(source);
      final handle = _soloud.play(source);
      _activeHandle = handle;
      if (!_soloud.getIsValidVoiceHandle(handle)) {
        throw StateError('The audio output device did not start playback');
      }
      while (_soloud.getIsValidVoiceHandle(handle)) {
        await Future<void>.delayed(_playbackPollInterval);
      }
    } finally {
      if (source != null && _activeSource == source) {
        await _releaseOutput(source);
      }
    }
  }

  @override
  Future<void> playTestTone({
    int frequencyHz = 1000,
    Duration duration = const Duration(milliseconds: 500),
  }) async {
    if (frequencyHz < 1000 || frequencyHz > 8000) {
      throw RangeError.range(frequencyHz, 1000, 8000, 'frequencyHz');
    }
    if (duration <= Duration.zero || duration > const Duration(seconds: 10)) {
      throw ArgumentError.value(duration, 'duration');
    }
    final samples = Float32List(
      sampleRate * duration.inMicroseconds ~/ Duration.microsecondsPerSecond,
    );
    for (var index = 0; index < samples.length; index++) {
      samples[index] =
          0.1 * math.sin(2 * math.pi * frequencyHz * index / sampleRate);
    }
    await playSamples(samples, sampleRate: sampleRate);
  }

  @override
  Future<void> stopPlayback() async {
    final source = _activeSource;
    if (source != null) await _releaseOutput(source);
  }

  @override
  Future<void> dispose() async {
    await stopCapture();
    await stopPlayback();
    await _recorder.dispose();
    if (_ownsOutputEngine && _soloud.isInitialized) {
      _soloud.deinit();
      _ownsOutputEngine = false;
    }
  }

  Future<void> _ensureOutputEngine() async {
    if (_soloud.isInitialized) return;
    await _soloud.init(
      sampleRate: sampleRate,
      bufferSize: _outputBufferSize,
      channels: Channels.mono,
    );
    _ownsOutputEngine = true;
  }

  Future<void> _releaseOutput(AudioSource source) async {
    final handle = _activeHandle;
    _activeHandle = null;
    _activeSource = null;
    if (!_soloud.isInitialized) return;
    if (handle != null && _soloud.getIsValidVoiceHandle(handle)) {
      await _soloud.stop(handle);
    }
    await _soloud.disposeSource(source);
  }
}
