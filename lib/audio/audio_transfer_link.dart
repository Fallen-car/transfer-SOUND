import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import '../dsp/mfsk.dart';
import '../protocol/frame.dart';
import '../protocol/transfer.dart';
import 'audio_adapter.dart';
import 'audio_packet_codec.dart';
import 'audio_packet_worker.dart';

typedef AudioFrameHandler = FutureOr<SoundFrame?> Function(SoundFrame frame);
typedef AudioPacketHandler =
    FutureOr<SoundFrame?> Function(AudioPacketDecodeResult packet);
typedef AudioSamplesHandler = void Function(Float32List samples);
typedef AudioSpectrumHandler = void Function(Float64List spectrumDbfs);

class AudioLinkError {
  const AudioLinkError({required this.error, required this.stackTrace});

  final Object error;
  final StackTrace stackTrace;
}

class AudioTransferLink implements TransferLink {
  AudioTransferLink({
    required AudioAdapter audio,
    AudioPacketCodec codec = const AudioPacketCodec(),
    AudioFrameHandler? onFrame,
    AudioPacketHandler? onPacket,
    AudioSamplesHandler? onSamples,
    AudioSpectrumHandler? onSpectrum,
    this.sampleRate = audioSampleRate,
    this.turnaroundDelay = const Duration(milliseconds: 100),
  }) : _audio = audio,
       _onFrame = onFrame,
       _onPacket = onPacket,
       _samplesHandler = onSamples,
       _spectrumHandler = onSpectrum,
       _worker = AudioPacketWorker(codec: codec, sampleRate: sampleRate) {
    if (turnaroundDelay < Duration.zero) {
      throw ArgumentError.value(turnaroundDelay, 'turnaroundDelay');
    }
    if (onFrame != null && onPacket != null) {
      throw ArgumentError('Provide only one of onFrame or onPacket');
    }
  }

  final AudioAdapter _audio;
  final AudioFrameHandler? _onFrame;
  final AudioPacketHandler? _onPacket;
  final AudioSamplesHandler? _samplesHandler;
  final AudioSpectrumHandler? _spectrumHandler;
  final AudioPacketWorker _worker;
  final int sampleRate;
  final Duration turnaroundDelay;
  final Queue<AudioPacketDecodeResult> _requests =
      Queue<AudioPacketDecodeResult>();
  final Queue<SoundFrame> _responses = Queue<SoundFrame>();
  final List<Completer<SoundFrame?>> _responseWaiters =
      <Completer<SoundFrame?>>[];
  final StreamController<AudioLinkError> _errorController =
      StreamController<AudioLinkError>.broadcast();
  StreamSubscription<Float32List>? _samplesSubscription;
  AudioLinkError? _failure;
  Future<void>? _stopFuture;
  MfsKMode _mode = MfsKMode.normal;
  bool _listening = false;
  bool _ownsCapture = false;
  bool _transmitting = false;
  bool _processingRequests = false;
  bool _disposed = false;
  int _rejectedPackets = 0;
  int _correctedSymbols = 0;
  int _correctedBits = 0;
  int _encodedBits = 0;
  double? _estimatedSnrDb;
  var _snrMeasurementCount = 0;
  String? _lastDecodeError;

  Stream<AudioLinkError> get errors => _errorController.stream;
  bool get isListening => _listening;
  int get rejectedPackets => _rejectedPackets;
  int get correctedSymbols => _correctedSymbols;
  double? get estimatedBer =>
      _encodedBits == 0 ? null : _correctedBits / _encodedBits;
  double? get estimatedSnrDb => _estimatedSnrDb;
  String? get lastDecodeError => _lastDecodeError;

  Duration get recommendedResponseTimeout => switch (_mode) {
    MfsKMode.safe => const Duration(seconds: 30),
    MfsKMode.normal => const Duration(seconds: 8),
    MfsKMode.fast => const Duration(seconds: 6),
  };

  Future<void> start() async {
    await _worker.start();
    await _startListening();
  }

  @override
  Future<void> setMode(TransferMode mode) async {
    _ensureOpen();
    _mode = switch (mode) {
      TransferMode.safe => MfsKMode.safe,
      TransferMode.normal => MfsKMode.normal,
      TransferMode.fast => MfsKMode.fast,
    };
  }

  @override
  Future<void> transmit(SoundFrame frame) async {
    _ensureOpen();
    if (!_listening) {
      throw StateError('Start the audio transfer link before transmitting');
    }
    if (_transmitting) throw StateError('Audio transmission is already active');

    _transmitting = true;
    Object? playbackError;
    StackTrace? playbackStackTrace;
    try {
      await _stopListening();
      await _audio.playSamples(
        await _worker.encode(frame, _mode),
        sampleRate: sampleRate,
      );
    } catch (error, stackTrace) {
      playbackError = error;
      playbackStackTrace = stackTrace;
    }

    try {
      if (!_disposed) await _startListening();
    } catch (error, stackTrace) {
      _transmitting = false;
      if (playbackError != null) {
        throw StateError(
          'Audio transmission failed ($playbackError), and microphone '
          'capture could not be restarted: $error',
        );
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
    _transmitting = false;
    if (playbackError != null) {
      Error.throwWithStackTrace(playbackError, playbackStackTrace!);
    }
  }

  @override
  Future<SoundFrame?> receiveResponse(Duration timeout) async {
    _ensureOpen();
    if (timeout <= Duration.zero) {
      throw ArgumentError.value(timeout, 'timeout');
    }
    final failure = _failure;
    if (failure != null) {
      Error.throwWithStackTrace(failure.error, failure.stackTrace);
    }
    if (_responses.isNotEmpty) return _responses.removeFirst();

    final waiter = Completer<SoundFrame?>();
    _responseWaiters.add(waiter);
    try {
      return await waiter.future.timeout(timeout, onTimeout: () => null);
    } finally {
      _responseWaiters.remove(waiter);
    }
  }

  Future<void> stop() async {
    if (_disposed) return;
    await _stopListening();
    await _worker.clearBufferedSamples();
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    try {
      await _stopListening();
    } finally {
      try {
        await _worker.dispose();
      } finally {
        final error = StateError('Audio transfer link was disposed');
        for (final waiter in _responseWaiters) {
          if (!waiter.isCompleted) waiter.completeError(error);
        }
        _responseWaiters.clear();
        await _errorController.close();
      }
    }
  }

  Future<void> _startListening() async {
    _ensureOpen();
    if (_listening) return;
    if (_audio.isCapturing) {
      throw StateError('The audio adapter is already capturing elsewhere');
    }
    await _audio.startCapture();
    _ownsCapture = true;
    try {
      _samplesSubscription = _audio.inputSamples.listen(
        _onSamples,
        onError: _onInputError,
        onDone: _onInputDone,
      );
      _listening = true;
    } catch (error, stackTrace) {
      try {
        await _audio.stopCapture();
        _ownsCapture = false;
      } catch (stopError) {
        throw StateError(
          'Could not subscribe to microphone samples ($error), and capture '
          'cleanup failed: $stopError',
        );
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  Future<void> _stopListening() {
    final stopping = _stopFuture;
    if (stopping != null) return stopping;
    final future = _stopListeningOnce();
    _stopFuture = future;
    return future.whenComplete(() {
      if (identical(_stopFuture, future)) _stopFuture = null;
    });
  }

  Future<void> _stopListeningOnce() async {
    final subscription = _samplesSubscription;
    _samplesSubscription = null;
    try {
      await subscription?.cancel();
    } finally {
      try {
        if (_ownsCapture && _audio.isCapturing) await _audio.stopCapture();
        _ownsCapture = false;
      } finally {
        _listening = false;
      }
    }
  }

  void _onSamples(Float32List samples) {
    if (_disposed || _failure != null) return;
    try {
      _samplesHandler?.call(samples);
    } catch (error, stackTrace) {
      _fail(error, stackTrace);
      return;
    }
    unawaited(_decodeSamples(samples));
  }

  Future<void> _decodeSamples(Float32List samples) async {
    try {
      final result = await _worker.addSamples(samples);
      _rejectedPackets = result.rejectedPackets;
      _lastDecodeError = result.lastError;
      _spectrumHandler?.call(result.spectrumDbfs);
      for (final packet in result.packets) {
        _correctedSymbols += packet.correctedSymbols;
        _correctedBits += packet.correctedBits;
        _encodedBits += packet.encodedBits;
        final packetSnr = packet.estimatedSnrDb;
        if (packetSnr != null) {
          _snrMeasurementCount++;
          _estimatedSnrDb =
              ((_estimatedSnrDb ?? 0) * (_snrMeasurementCount - 1) +
                  packetSnr) /
              _snrMeasurementCount;
        }
        final frame = packet.frame;
        final handler = _onFrame;
        if (handler == null && _onPacket == null) {
          _deliverResponse(frame);
        } else if (frame.type != FrameType.acknowledgement &&
            frame.type != FrameType.negativeAcknowledgement) {
          _requests.addLast(packet);
        }
      }
      _processRequests();
    } catch (error, stackTrace) {
      _fail(error, stackTrace);
    }
  }

  void _processRequests() {
    if (_processingRequests ||
        _disposed ||
        _failure != null ||
        _requests.isEmpty) {
      return;
    }
    _processingRequests = true;
    unawaited(_drainRequests());
  }

  Future<void> _drainRequests() async {
    try {
      while (_requests.isNotEmpty && !_disposed) {
        final packet = _requests.removeFirst();
        final packetHandler = _onPacket;
        final response = packetHandler != null
            ? await packetHandler(packet)
            : await _onFrame!(packet.frame);
        if (response == null) continue;
        if (turnaroundDelay > Duration.zero) {
          await Future<void>.delayed(turnaroundDelay);
        }
        await transmit(response);
      }
    } catch (error, stackTrace) {
      _fail(error, stackTrace);
    } finally {
      _processingRequests = false;
      _processRequests();
    }
  }

  void _deliverResponse(SoundFrame frame) {
    while (_responseWaiters.isNotEmpty) {
      final waiter = _responseWaiters.removeAt(0);
      if (waiter.isCompleted) continue;
      waiter.complete(frame);
      return;
    }
    _responses.addLast(frame);
  }

  void _onInputError(Object error, StackTrace stackTrace) {
    _fail(error, stackTrace);
  }

  void _onInputDone() {
    if (_disposed || !_listening) return;
    _fail(
      StateError('Microphone sample stream ended unexpectedly'),
      StackTrace.current,
    );
  }

  void _fail(Object error, StackTrace stackTrace) {
    if (_failure != null || _disposed) return;
    final failure = AudioLinkError(error: error, stackTrace: stackTrace);
    _failure = failure;
    _errorController.add(failure);
    for (final waiter in _responseWaiters) {
      if (!waiter.isCompleted) waiter.completeError(error, stackTrace);
    }
    _responseWaiters.clear();
    unawaited(
      _stopListening().catchError((
        Object cleanupError,
        StackTrace cleanupTrace,
      ) {
        if (!_errorController.isClosed) {
          _errorController.add(
            AudioLinkError(error: cleanupError, stackTrace: cleanupTrace),
          );
        }
      }),
    );
  }

  void _ensureOpen() {
    if (_disposed) throw StateError('Audio transfer link is disposed');
    final failure = _failure;
    if (failure != null) {
      Error.throwWithStackTrace(failure.error, failure.stackTrace);
    }
  }
}
