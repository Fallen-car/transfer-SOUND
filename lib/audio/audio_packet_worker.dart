import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import '../dsp/mfsk.dart';
import '../dsp/audio_spectrum.dart';
import '../protocol/frame.dart';
import 'audio_packet_codec.dart';
import 'audio_packet_stream_decoder.dart';

class AudioPacketWorker {
  AudioPacketWorker({
    AudioPacketCodec codec = const AudioPacketCodec(),
    required this.sampleRate,
    this.maxPacketDuration = const Duration(minutes: 2),
  }) : _codec = codec {
    if (sampleRate != 44100 && sampleRate != 48000) {
      throw RangeError.value(sampleRate, 'sampleRate', 'Use 44100 or 48000');
    }
    if (maxPacketDuration <= Duration.zero) {
      throw ArgumentError.value(maxPacketDuration, 'maxPacketDuration');
    }
  }

  final AudioPacketCodec _codec;
  final int sampleRate;
  final Duration maxPacketDuration;
  final ReceivePort _messages = ReceivePort();
  final ReceivePort _errors = ReceivePort();
  final ReceivePort _exits = ReceivePort();
  final Map<int, Completer<Object?>> _pending = <int, Completer<Object?>>{};
  Isolate? _isolate;
  SendPort? _workerPort;
  Completer<void>? _ready;
  int _nextRequestId = 0;
  bool _started = false;
  bool _closing = false;
  bool _disposed = false;
  AudioPacketWorkerException? _failure;

  Future<void> start() async {
    if (_disposed) throw StateError('Audio packet worker is disposed');
    if (_failure case final failure?) {
      throw failure;
    }
    if (_started) return;

    _ready = Completer<void>();
    _messages.listen(_onMessage);
    _errors.listen(_onIsolateError);
    _exits.listen(_onIsolateExit);
    _isolate = await Isolate.spawn<_AudioPacketWorkerBootstrap>(
      _audioPacketWorkerMain,
      _AudioPacketWorkerBootstrap(
        responsePort: _messages.sendPort,
        codec: _codec,
        sampleRate: sampleRate,
        maxPacketDuration: maxPacketDuration,
      ),
      onError: _errors.sendPort,
      onExit: _exits.sendPort,
      errorsAreFatal: true,
    );
    try {
      await _ready!.future.timeout(const Duration(seconds: 5));
      _started = true;
    } on TimeoutException {
      _fail(
        const AudioPacketWorkerException(
          'Audio packet worker did not start within five seconds',
          '',
        ),
      );
      rethrow;
    }
  }

  Future<AudioPacketWorkerResult> addSamples(Float32List samples) async {
    final result = await _request<AudioPacketWorkerResult>('samples', samples);
    return result;
  }

  Future<Float32List> encode(SoundFrame frame, MfsKMode mode) =>
      _request<Float32List>('encode', [frame, mode.index]);

  Future<void> clearBufferedSamples() async {
    await _request<bool>('clear');
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _closing = true;
    try {
      if (_started && _failure == null) {
        await _request<bool>('close');
      }
    } finally {
      _disposed = true;
      _isolate?.kill(priority: Isolate.immediate);
      _messages.close();
      _errors.close();
      _exits.close();
      final failure =
          _failure ??
          const AudioPacketWorkerException(
            'Audio packet worker was disposed',
            '',
          );
      for (final request in _pending.values) {
        if (!request.isCompleted) request.completeError(failure);
      }
      _pending.clear();
    }
  }

  Future<T> _request<T>(String operation, [Object? payload]) async {
    if (_disposed || (_closing && operation != 'close')) {
      throw StateError('Audio packet worker is not available');
    }
    final failure = _failure;
    if (failure != null) throw failure;
    if (!_started || _workerPort == null) {
      throw StateError('Audio packet worker has not been started');
    }

    final requestId = _nextRequestId++;
    final completer = Completer<Object?>();
    _pending[requestId] = completer;
    _workerPort!.send([requestId, operation, payload]);
    try {
      return await completer.future.then((result) => result as T);
    } finally {
      _pending.remove(requestId);
    }
  }

  void _onMessage(Object? message) {
    if (message is SendPort) {
      _workerPort = message;
      final ready = _ready;
      if (ready != null && !ready.isCompleted) ready.complete();
      return;
    }
    if (message is! List<Object?> || message.length != 3) {
      _fail(
        AudioPacketWorkerException(
          'Audio packet worker sent an invalid response',
          '$message',
        ),
      );
      return;
    }
    final requestId = message[0];
    final succeeded = message[1];
    if (requestId is! int || succeeded is! bool) {
      _fail(
        AudioPacketWorkerException(
          'Audio packet worker sent an invalid response',
          '$message',
        ),
      );
      return;
    }
    final completer = _pending[requestId];
    if (completer == null || completer.isCompleted) return;
    if (succeeded) {
      completer.complete(message[2]);
    } else {
      final details = message[2];
      final error = details is List<Object?>
          ? AudioPacketWorkerException(
              '${details[0]}',
              details.length > 1 ? '${details[1]}' : '',
            )
          : AudioPacketWorkerException('$details', '');
      completer.completeError(error);
    }
  }

  void _onIsolateError(Object? error) {
    _fail(AudioPacketWorkerException('Audio packet worker crashed', '$error'));
  }

  void _onIsolateExit(Object? _) {
    if (!_closing && !_disposed) {
      _fail(
        const AudioPacketWorkerException(
          'Audio packet worker exited unexpectedly',
          '',
        ),
      );
    }
  }

  void _fail(AudioPacketWorkerException error) {
    if (_failure != null || _disposed) return;
    _failure = error;
    final ready = _ready;
    if (ready != null && !ready.isCompleted) {
      ready.completeError(error);
    }
    for (final request in _pending.values) {
      if (!request.isCompleted) request.completeError(error);
    }
    _pending.clear();
  }
}

class AudioPacketWorkerResult {
  const AudioPacketWorkerResult({
    required this.packets,
    required this.spectrumDbfs,
    required this.rejectedPackets,
    required this.lastError,
  });

  final List<AudioPacketDecodeResult> packets;
  final Float64List spectrumDbfs;
  final int rejectedPackets;
  final String? lastError;
}

class AudioPacketWorkerException implements Exception {
  const AudioPacketWorkerException(this.message, this.remoteStackTrace);

  final String message;
  final String remoteStackTrace;

  @override
  String toString() => remoteStackTrace.isEmpty
      ? 'AudioPacketWorkerException: $message'
      : 'AudioPacketWorkerException: $message\n$remoteStackTrace';
}

class _AudioPacketWorkerBootstrap {
  const _AudioPacketWorkerBootstrap({
    required this.responsePort,
    required this.codec,
    required this.sampleRate,
    required this.maxPacketDuration,
  });

  final SendPort responsePort;
  final AudioPacketCodec codec;
  final int sampleRate;
  final Duration maxPacketDuration;
}

void _audioPacketWorkerMain(_AudioPacketWorkerBootstrap bootstrap) {
  final commands = ReceivePort();
  final decoder = AudioPacketStreamDecoder(
    codec: bootstrap.codec,
    sampleRate: bootstrap.sampleRate,
    maxPacketDuration: bootstrap.maxPacketDuration,
  );
  bootstrap.responsePort.send(commands.sendPort);
  commands.listen((message) {
    if (message is! List<Object?> || message.length != 3) return;
    final requestId = message[0];
    final operation = message[1];
    if (requestId is! int || operation is! String) return;

    try {
      Object? result;
      switch (operation) {
        case 'samples':
          final samples = message[2];
          if (samples is! Float32List) {
            throw const FormatException('Expected Float32List audio samples');
          }
          result = AudioPacketWorkerResult(
            packets: decoder.addPackets(samples),
            spectrumDbfs: const AudioSpectrumAnalyzer().analyzeDbfs(
              samples,
              sampleRate: bootstrap.sampleRate,
            ),
            rejectedPackets: decoder.rejectedPackets,
            lastError: decoder.lastError,
          );
          break;
        case 'encode':
          final request = message[2];
          final frame = request is List<Object?> && request.length == 2
              ? request[0]
              : null;
          final modeIndex = request is List<Object?> && request.length == 2
              ? request[1]
              : null;
          if (frame is! SoundFrame ||
              modeIndex is! int ||
              modeIndex < 0 ||
              modeIndex >= MfsKMode.values.length) {
            throw const FormatException('Invalid audio encode request');
          }
          result = bootstrap.codec.encode(
            frame,
            MfsKMode.values[modeIndex],
            sampleRate: bootstrap.sampleRate,
          );
          break;
        case 'clear':
          decoder.clearBufferedSamples();
          result = true;
          break;
        case 'close':
          result = true;
          break;
        default:
          throw FormatException('Unknown audio worker operation: $operation');
      }
      bootstrap.responsePort.send([requestId, true, result]);
      if (operation == 'close') commands.close();
    } catch (error, stackTrace) {
      bootstrap.responsePort.send([
        requestId,
        false,
        [error.toString(), stackTrace.toString()],
      ]);
    }
  });
}
