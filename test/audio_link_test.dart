import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sound_modem/audio/audio_adapter.dart';
import 'package:sound_modem/audio/audio_packet_worker.dart';
import 'package:sound_modem/audio/audio_transfer_link.dart';
import 'package:sound_modem/dsp/mfsk.dart';
import 'package:sound_modem/protocol/frame.dart';
import 'package:sound_modem/protocol/transfer.dart';

void main() {
  test(
    'Audio packet worker encodes and decodes each modulation mode',
    () async {
      final worker = AudioPacketWorker(sampleRate: audioSampleRate);
      final frame = SoundFrame(
        type: FrameType.data,
        sequence: 7,
        payload: List<int>.generate(24, (index) => (index * 31 + 9) & 0xFF),
      );
      await worker.start();

      try {
        for (final mode in MfsKMode.values) {
          final samples = await worker.encode(frame, mode);
          final result = await worker.addSamples(samples);
          expect(result.packets, hasLength(1), reason: mode.name);
          expect(result.spectrumDbfs, hasLength(16), reason: mode.name);
          expect(
            result.packets.single.frame.payload,
            frame.payload,
            reason: mode.name,
          );
          expect(result.packets.single.correctedSymbols, 0);
          expect(result.packets.single.correctedBits, 0);
          expect(result.packets.single.estimatedBer, 0);
          expect(result.packets.single.estimatedSnrDb, isNotNull);
          await worker.clearBufferedSamples();
        }
      } finally {
        await worker.dispose();
      }
    },
  );

  test('Audio transfer link verifies a full two-way packet exchange', () async {
    final senderAudio = _LoopbackAudioAdapter();
    final receiverAudio = _LoopbackAudioAdapter();
    senderAudio.peer = receiverAudio;
    receiverAudio.peer = senderAudio;
    final receiver = TransferReceiver();
    var observedSampleCount = 0;
    final senderLink = AudioTransferLink(
      audio: senderAudio,
      onSamples: (samples) => observedSampleCount += samples.length,
    );
    final receivedModes = <MfsKMode>[];
    final receiverLink = AudioTransferLink(
      audio: receiverAudio,
      onPacket: (packet) {
        receivedModes.add(packet.mode);
        return receiver.handleFrame(packet.frame);
      },
    );
    await receiverLink.start();
    await senderLink.start();

    try {
      final payload = List<int>.generate(
        37,
        (index) => (index * 47 + 13) & 0xFF,
      );
      final result = await ReliableTransferSender().send(
        payload,
        link: senderLink,
        kind: TransferContentKind.text,
        sessionId: 0x10203040,
        maxRetries: 0,
        allowOneWayFallback: false,
        responseTimeout: const Duration(seconds: 5),
        initialMode: TransferMode.fast,
      );

      expect(result.status, TransferStatus.completed);
      expect(result.checksumVerified, isTrue);
      expect(receiver.status, ReceiverStatus.completed);
      expect(receiver.receipt!.payload, payload);
      expect(receivedModes, isNotEmpty);
      expect(receivedModes, everyElement(MfsKMode.fast));
      expect(observedSampleCount, greaterThan(0));
    } finally {
      await senderLink.dispose();
      await receiverLink.dispose();
    }
  });

  test('Audio transfer link verifies a full 100 KiB payload', () async {
    final senderAudio = _LoopbackAudioAdapter();
    final receiverAudio = _LoopbackAudioAdapter();
    senderAudio.peer = receiverAudio;
    receiverAudio.peer = senderAudio;
    final receiver = TransferReceiver();
    final senderLink = AudioTransferLink(
      audio: senderAudio,
      turnaroundDelay: Duration.zero,
    );
    final receiverLink = AudioTransferLink(
      audio: receiverAudio,
      onFrame: receiver.handleFrame,
      turnaroundDelay: Duration.zero,
    );
    final random = Random(2026);
    final payload = List<int>.generate(
      maxTransferBytes,
      (_) => random.nextInt(256),
    );
    await receiverLink.start();
    await senderLink.start();

    try {
      final result = await ReliableTransferSender().send(
        payload,
        link: senderLink,
        kind: TransferContentKind.file,
        name: 'loopback.bin',
        sessionId: 0x50607080,
        maxRetries: 0,
        allowOneWayFallback: false,
        responseTimeout: const Duration(seconds: 10),
        initialMode: TransferMode.normal,
      );

      expect(result.status, TransferStatus.completed);
      expect(result.checksumVerified, isTrue);
      expect(result.acknowledgedPackets, 100);
      expect(receiver.receipt!.payload, payload);
    } finally {
      await senderLink.dispose();
      await receiverLink.dispose();
    }
  });

  test('Audio transfer link restores capture when playback fails', () async {
    final audio = _LoopbackAudioAdapter()..failNextPlayback = true;
    final link = AudioTransferLink(audio: audio);
    await link.start();

    await expectLater(
      link.transmit(
        SoundFrame(type: FrameType.hello, sequence: 0, payload: [1, 2, 3, 4]),
      ),
      throwsStateError,
    );
    expect(link.isListening, isTrue);
    expect(audio.isCapturing, isTrue);

    await link.dispose();
  });

  test(
    'Audio transfer link releases capture once when failure races disposal',
    () async {
      final audio = _LoopbackAudioAdapter();
      final link = AudioTransferLink(audio: audio);
      await link.start();
      audio.stopGate = Completer<void>();
      final errorFuture = link.errors.first;
      audio.emitError(StateError('simulated microphone failure'));

      final error = await errorFuture;
      expect(error.error, isA<StateError>());
      final disposeFuture = link.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(audio.stopCaptureCount, 1);
      audio.stopGate!.complete();
      await disposeFuture;
      expect(link.isListening, isFalse);
      expect(audio.isCapturing, isFalse);
    },
  );

  test('Audio transfer link response wait expires as unconfirmed', () async {
    final link = AudioTransferLink(audio: _LoopbackAudioAdapter());
    await link.start();

    expect(await link.receiveResponse(const Duration(milliseconds: 5)), isNull);

    await link.dispose();
  });
}

class _LoopbackAudioAdapter implements AudioAdapter {
  _LoopbackAudioAdapter? peer;
  StreamController<Float32List>? _input;
  bool _capturing = false;
  bool failNextPlayback = false;
  Completer<void>? stopGate;
  int stopCaptureCount = 0;

  @override
  Stream<Float32List> get inputSamples =>
      _input?.stream ?? const Stream<Float32List>.empty();

  @override
  bool get isCapturing => _capturing;

  @override
  Future<void> changeInputDevice(String? inputDeviceId) async {}

  @override
  Future<void> changeOutputDevice(int? outputDeviceId) async {}

  @override
  Future<void> dispose() => stopCapture();

  @override
  Future<bool> hasMicrophonePermission() async => true;

  @override
  Future<List<AudioInputDevice>> listInputDevices() async => const [];

  @override
  Future<List<AudioOutputDevice>> listOutputDevices() async => const [];

  @override
  Future<void> playSamples(
    Float32List samples, {
    int sampleRate = audioSampleRate,
  }) async {
    if (failNextPlayback) {
      failNextPlayback = false;
      throw StateError('simulated speaker failure');
    }
    final receiver = peer;
    final input = receiver?._input;
    if (receiver == null || !receiver.isCapturing || input == null) {
      throw StateError('peer microphone is not listening');
    }
    for (var start = 0; start < samples.length; start += 4096) {
      final end = (start + 4096).clamp(0, samples.length).toInt();
      input.add(Float32List.fromList(samples.sublist(start, end)));
    }
  }

  @override
  Future<void> playTestTone({
    int frequencyHz = 1000,
    Duration duration = const Duration(milliseconds: 500),
  }) async {}

  @override
  Future<void> setOutputVolume(double volume) async {}

  @override
  Future<void> startCapture({String? inputDeviceId}) async {
    if (_capturing) throw StateError('capture already active');
    _input = StreamController<Float32List>.broadcast(sync: true);
    _capturing = true;
  }

  @override
  Future<void> stopCapture() async {
    stopCaptureCount++;
    await stopGate?.future;
    final input = _input;
    _input = null;
    _capturing = false;
    if (input != null && !input.isClosed) await input.close();
  }

  @override
  Future<void> stopPlayback() async {}

  void emitError(Object error) {
    _input!.addError(error, StackTrace.current);
  }
}
