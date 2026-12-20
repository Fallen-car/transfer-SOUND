import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sound_modem/app.dart';
import 'package:sound_modem/audio/audio_adapter.dart';
import 'package:sound_modem/audio/audio_packet_codec.dart';
import 'package:sound_modem/dsp/mfsk.dart';
import 'package:sound_modem/protocol/crc.dart';
import 'package:sound_modem/protocol/frame.dart';
import 'package:sound_modem/protocol/transfer.dart' as protocol;
import 'package:sound_modem/screens/history_screen.dart';
import 'package:sound_modem/screens/receive_screen.dart';
import 'package:sound_modem/screens/send_screen.dart';
import 'package:sound_modem/storage/transfer_history.dart';
import 'package:sound_modem/theme/app_theme.dart';

void main() {
  testWidgets('Home opens Send, Receive, and Text Chat', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpApp(tester);

    expect(find.text('Move data.\nBy sound.'), findsOneWidget);
    expect(find.text('AUDIO LINK AVAILABLE'), findsOneWidget);
    final sendLabel = find.text('SEND').first;
    expect(
      tester.widget<Text>(sendLabel).style?.color,
      Theme.of(tester.element(sendLabel)).colorScheme.onPrimary,
    );

    await tester.tap(find.text('SEND'));
    await tester.pumpAndSettle();
    expect(find.text('Prepare a message'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('RECEIVE'));
    await tester.pumpAndSettle();
    expect(find.text('Ready when the audio link is.'), findsOneWidget);
    expect(find.text('LIVE SPECTROGRAM · dBFS'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('TEXT CHAT'));
    await tester.pumpAndSettle();
    expect(find.text('Short messages, sent by sound.'), findsOneWidget);
  });

  testWidgets('Send estimate reacts to payload and transfer mode', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _pumpApp(tester);
    await tester.tap(find.text('SEND'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey<String>('send-message')),
      List<String>.filled(1500, 'a').join(),
    );
    await tester.pump();
    expect(find.text('1500 B'), findsOneWidget);
    expect(find.text('~14 sec'), findsOneWidget);

    await tester.tap(find.text('Safe'));
    await tester.pump();
    expect(find.text('200 bit/s'), findsOneWidget);
    expect(find.text('~1 min'), findsOneWidget);

    final startButton = tester.widget<FilledButton>(
      find.byKey(const ValueKey<String>('send-start')),
    );
    expect(startButton.onPressed, isNotNull);
    expect(find.text('SEND BY SOUND'), findsOneWidget);
  });

  testWidgets('Send reports playback failure without claiming delivery', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final audio = await _pumpApp(tester);
    audio.failPlayback = true;

    await tester.tap(find.text('SEND'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('send-message')),
      'test payload',
    );
    await tester.pump();
    final sendButton = find.byKey(const ValueKey<String>('send-start'));
    await tester.ensureVisible(sendButton);
    final onPressed = tester.widget<FilledButton>(sendButton).onPressed;
    expect(onPressed, isNotNull);
    await tester.runAsync(() async {
      onPressed!();
      await Future<void>.delayed(const Duration(seconds: 1));
    });
    await tester.pumpAndSettle();

    expect(audio.startCaptureCount, greaterThan(0));
    expect(audio.playSamplesCount, 1);
    expect(find.textContaining('Transfer failed:'), findsOneWidget);
    expect(find.text('FAILED'), findsOneWidget);
    expect(find.text('EVENT LOG'), findsOneWidget);
    expect(find.text('Transfer failed'), findsOneWidget);
    expect(find.text('CHECKSUM VERIFIED'), findsNothing);
    expect(audio.isCapturing, isFalse);
  });

  testWidgets('Over-limit UTF-8 input is rejected without partial corruption', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _pumpApp(tester);
    await tester.tap(find.text('SEND'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('send-message')),
      List<String>.filled(2049, '🙂').join(),
    );
    await tester.pump();
    expect(find.text('0 B'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey<String>('send-message')),
      List<String>.filled(1024, '🙂').join(),
    );
    await tester.pump();
    expect(find.text('4096 B'), findsOneWidget);
    expect(find.text('4096 / 4096 bytes'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey<String>('send-message')),
      List<String>.filled(1025, '🙂').join(),
    );
    await tester.pump();
    expect(find.text('4096 B'), findsOneWidget);
  });

  testWidgets('History and settings navigation work on compact widths', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final audio = await _pumpApp(tester);
    await tester.tap(find.text('History').last);
    await tester.pumpAndSettle();
    expect(find.text('No transfers yet'), findsOneWidget);
    expect(find.textContaining('final checksum is verified'), findsOneWidget);

    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();
    expect(find.text('Appearance'), findsOneWidget);
    expect(find.text('DEVICE CHECK'), findsOneWidget);

    await tester.tap(find.text('Paper'));
    await tester.pumpAndSettle();
    expect(
      Theme.of(
        tester.element(find.text('Settings').first),
      ).colorScheme.brightness,
      Brightness.light,
    );
    expect(audio.isCapturing, isFalse);
  });

  testWidgets('History displays verified metadata without payload contents', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final entry = TransferHistoryEntry(
      id: 'received-file',
      name: 'field-notes.txt',
      kind: protocol.TransferContentKind.file,
      direction: TransferDirection.received,
      mode: protocol.TransferMode.normal,
      status: protocol.TransferStatus.completed,
      checksumVerified: true,
      byteLength: 1024,
      packetCount: 1,
      resentPackets: 0,
      finishedAt: DateTime.utc(2026, 1, 2, 15, 4),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: SoundModemTheme.build(SoundTheme.phosphor),
        home: Scaffold(body: HistoryScreen(loadEntries: () async => [entry])),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('field-notes.txt'), findsOneWidget);
    expect(find.text('Received · 1.0 KB'), findsOneWidget);
    expect(find.text('VERIFIED'), findsOneWidget);
    expect(find.textContaining('not saved'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('History load failures can be retried', (tester) async {
    var attempts = 0;
    Future<List<TransferHistoryEntry>> loadEntries() async {
      attempts++;
      if (attempts == 1) throw StateError('local store unavailable');
      return const [];
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: SoundModemTheme.build(SoundTheme.phosphor),
        home: Scaffold(body: HistoryScreen(loadEntries: loadEntries)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('History could not be loaded'), findsOneWidget);
    expect(find.textContaining('local store unavailable'), findsOneWidget);

    await tester.tap(find.text('RETRY'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.text('No transfers yet'), findsOneWidget);
  });

  testWidgets('Expanded layout uses a navigation rail', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpApp(tester);

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('Receive starts and stops live microphone capture', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final audio = await _pumpApp(tester);

    await tester.tap(find.text('RECEIVE'));
    await tester.pumpAndSettle();
    final startButton = tester.widget<FilledButton>(
      find.byKey(const ValueKey<String>('receive-listening-toggle')),
    );
    final start = startButton.onPressed;
    expect(start, isNotNull);
    await tester.runAsync(() async {
      start!();
      await Future<void>.delayed(const Duration(seconds: 1));
    });
    await tester.pumpAndSettle();
    expect(audio.isCapturing, isTrue);
    expect(find.text('MICROPHONE ACTIVE'), findsOneWidget);

    audio.emitSamples(
      Float32List.fromList(
        List<double>.generate(
          480,
          (index) => 0.2 * math.sin(2 * math.pi * index / 48),
        ),
      ),
    );
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('receive-input-level')),
      findsOneWidget,
    );
    expect(find.text('STOP LISTENING'), findsOneWidget);

    final toggleButton = find.byKey(
      const ValueKey<String>('receive-listening-toggle'),
    );
    await tester.ensureVisible(toggleButton);
    final stopButton = tester.widget<FilledButton>(toggleButton);
    expect(stopButton.onPressed, isNotNull);
    final stop = stopButton.onPressed;
    await tester.runAsync(() async {
      stop!();
      await Future<void>.delayed(const Duration(seconds: 1));
    });
    await tester.pumpAndSettle();
    expect(audio.stopCaptureCount, 1);
    expect(audio.isCapturing, isFalse);
    expect(find.text('MICROPHONE IDLE'), findsOneWidget);
  });

  testWidgets('Receive displays and saves only checksum-verified files', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final audio = _FakeAudioAdapter();
    final recorded = <TransferHistoryEntry>[];
    String? savedName;
    List<int>? savedBytes;
    await tester.pumpWidget(
      MaterialApp(
        theme: SoundModemTheme.build(SoundTheme.phosphor),
        home: ReceiveScreen(
          audio: audio,
          recordHistory: (entry) async => recorded.add(entry),
          saveFile: (name, bytes) async {
            savedName = name;
            savedBytes = bytes;
            return 'test destination';
          },
        ),
      ),
    );

    final session = 0x01020304;
    final payload = [0, 1, 2, 127, 128, 254, 255];
    final metadata = protocol.TransferMetadata(
      kind: protocol.TransferContentKind.file,
      name: r'..\..\payload.bin',
      mimeType: 'application/octet-stream',
      originalSize: payload.length,
      transmittedSize: payload.length,
      packetCount: 1,
      checksum: Crc.crc32Ieee(payload),
      chunkSize: protocol.transferChunkSize,
      isCompressed: false,
    );
    final frames = [
      SoundFrame(type: FrameType.hello, sequence: 0, payload: _uint32(session)),
      SoundFrame(
        type: FrameType.metadata,
        sequence: 0,
        payload: [..._uint32(session), ...metadata.encode()],
      ),
      SoundFrame(
        type: FrameType.data,
        sequence: 0,
        payload: [..._uint32(session), ..._uint32(0), ...payload],
      ),
      SoundFrame(
        type: FrameType.end,
        sequence: 1,
        payload: [..._uint32(session), ..._uint32(metadata.checksum)],
      ),
    ];
    const codec = AudioPacketCodec();
    final packets = [
      for (final frame in frames) codec.encode(frame, MfsKMode.fast),
    ];

    final startButton = tester.widget<FilledButton>(
      find.byKey(const ValueKey<String>('receive-listening-toggle')),
    );
    final start = startButton.onPressed;
    expect(start, isNotNull);
    await tester.runAsync(() async {
      start!();
      await Future<void>.delayed(const Duration(seconds: 1));
    });
    await tester.pumpAndSettle();

    for (var index = 0; index < packets.length; index++) {
      await tester.runAsync(() async {
        audio.emitSamples(packets[index]);
        final deadline = DateTime.now().add(const Duration(seconds: 15));
        while (audio.playSamplesCount <= index &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
    }

    expect(find.text('CHECKSUM VERIFIED'), findsOneWidget);
    expect(find.textContaining('EST. SNR'), findsOneWidget);
    expect(find.textContaining('FEC BER EST.'), findsOneWidget);
    expect(find.text('Final checksum verified'), findsOneWidget);
    expect(recorded, hasLength(1));
    expect(recorded.single.checksumVerified, isTrue);
    expect(recorded.single.direction, TransferDirection.received);
    expect(find.textContaining('not yet available'), findsNothing);

    final saveButton = find.text('SAVE RECEIVED FILE');
    await tester.ensureVisible(saveButton);
    await tester.tap(saveButton);
    await tester.pumpAndSettle();
    expect(savedName, 'payload.bin');
    expect(savedBytes, payload);
    expect(find.text('Saved to test destination'), findsOneWidget);

    final rejectedSession = session + 1;
    final rejectedFrames = [
      SoundFrame(
        type: FrameType.hello,
        sequence: 0,
        payload: _uint32(rejectedSession),
      ),
      SoundFrame(
        type: FrameType.metadata,
        sequence: 0,
        payload: [..._uint32(rejectedSession), ...metadata.encode()],
      ),
      SoundFrame(
        type: FrameType.data,
        sequence: 0,
        payload: [..._uint32(rejectedSession), ..._uint32(0), ...payload],
      ),
      SoundFrame(
        type: FrameType.end,
        sequence: 1,
        payload: [
          ..._uint32(rejectedSession),
          ..._uint32(metadata.checksum ^ 1),
        ],
      ),
    ];
    final rejectedPackets = [
      for (final frame in rejectedFrames) codec.encode(frame, MfsKMode.fast),
    ];
    for (var index = 0; index < rejectedPackets.length; index++) {
      await tester.runAsync(() async {
        audio.emitSamples(rejectedPackets[index]);
        final expectedAckCount = packets.length + index + 1;
        final deadline = DateTime.now().add(const Duration(seconds: 15));
        while (audio.playSamplesCount < expectedAckCount &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
    }

    expect(find.text('TRANSFER FAILED'), findsOneWidget);
    expect(find.textContaining('checksum did not match'), findsOneWidget);
    expect(find.text('CHECKSUM VERIFIED'), findsNothing);
    expect(find.text('SAVE RECEIVED FILE'), findsNothing);
    expect(recorded, hasLength(1));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await audio.dispose();
    });
  });

  testWidgets('Settings plays a test tone and reports calibration level', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final audio = await _pumpApp(tester);

    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('PLAY TEST TONE'));
    await tester.tap(find.text('PLAY TEST TONE'));
    await tester.pumpAndSettle();
    expect(audio.testToneCount, 1);
    expect(audio.isCapturing, isFalse);

    await tester.ensureVisible(find.text('CALIBRATE'));
    await tester.tap(find.text('CALIBRATE'));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pumpAndSettle();
    expect(audio.testToneCount, 2);
    expect(audio.startCaptureCount, 1);
    expect(audio.stopCaptureCount, 1);
    expect(audio.isCapturing, isFalse);
    expect(audio.lastToneHadListener, isTrue);
    expect(find.textContaining('Calibration failed'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('calibration-result')),
      findsOneWidget,
    );
    final result = tester.widget<Text>(
      find.byKey(const ValueKey<String>('calibration-result')),
    );
    expect(result.data, contains('received at -23.0 dBFS'));
  });

  testWidgets(
    'Receive reports denied microphone permission without listening',
    (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final audio = await _pumpApp(tester);
      audio.microphonePermissionGranted = false;

      await tester.tap(find.text('RECEIVE'));
      await tester.pumpAndSettle();
      final startButton = tester.widget<FilledButton>(
        find.byKey(const ValueKey<String>('receive-listening-toggle')),
      );
      final start = startButton.onPressed;
      expect(start, isNotNull);
      await tester.runAsync(() async {
        start!();
        await Future<void>.delayed(const Duration(seconds: 1));
      });
      await tester.pumpAndSettle();

      expect(audio.isCapturing, isFalse);
      expect(
        find.textContaining('Microphone permission was denied'),
        findsOneWidget,
      );
      expect(find.text('MICROPHONE IDLE'), findsOneWidget);
    },
  );

  testWidgets('Send file picker accepts 100 KB and rejects larger files', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final selectedFiles = <PlatformFile>[
      PlatformFile(name: 'boundary.bin', size: protocol.maxTransferBytes),
      PlatformFile(name: 'too-large.bin', size: protocol.maxTransferBytes + 1),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: SoundModemTheme.build(SoundTheme.phosphor),
        home: SendScreen(
          audio: _FakeAudioAdapter(),
          pickFile: () async => selectedFiles.removeAt(0),
        ),
      ),
    );

    await tester.tap(find.text('FILE'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CHOOSE A FILE'));
    await tester.pumpAndSettle();
    expect(find.text('boundary.bin'), findsOneWidget);
    expect(find.text('100.0 KB'), findsOneWidget);
    expect(find.text('102400 B'), findsOneWidget);

    await tester.tap(find.text('CHOOSE A DIFFERENT FILE'));
    await tester.pumpAndSettle();
    expect(find.textContaining('too-large.bin is 102401 B'), findsOneWidget);
    expect(find.text('boundary.bin'), findsNothing);
    expect(find.text('0 B'), findsOneWidget);
  });
}

List<int> _uint32(int value) => [
  (value >> 24) & 0xFF,
  (value >> 16) & 0xFF,
  (value >> 8) & 0xFF,
  value & 0xFF,
];

Future<_FakeAudioAdapter> _pumpApp(WidgetTester tester) async {
  final audio = _FakeAudioAdapter();
  await tester.pumpWidget(
    SoundModemApp(
      audioAdapter: audio,
      loadHistory: () async => const <TransferHistoryEntry>[],
    ),
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await audio.dispose();
  });
  return audio;
}

class _FakeAudioAdapter implements AudioAdapter {
  StreamController<Float32List>? _controller;
  bool _isCapturing = false;
  bool _disposed = false;
  int testToneCount = 0;
  int startCaptureCount = 0;
  int stopCaptureCount = 0;
  int playSamplesCount = 0;
  bool lastToneHadListener = false;
  bool microphonePermissionGranted = true;
  bool failPlayback = false;

  @override
  Stream<Float32List> get inputSamples =>
      _controller?.stream ?? const Stream<Float32List>.empty();

  @override
  bool get isCapturing => _isCapturing;

  void emitSamples(Float32List samples) => _controller!.add(samples);

  @override
  Future<void> changeInputDevice(String? inputDeviceId) async {}

  @override
  Future<void> changeOutputDevice(int? outputDeviceId) async {}

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await stopCapture();
  }

  @override
  Future<bool> hasMicrophonePermission() async => microphonePermissionGranted;

  @override
  Future<List<AudioInputDevice>> listInputDevices() async => const [
    AudioInputDevice(id: 'mic-1', name: 'Built-in microphone'),
  ];

  @override
  Future<List<AudioOutputDevice>> listOutputDevices() async => const [
    AudioOutputDevice(id: 1, name: 'Default speaker', isDefault: true),
  ];

  @override
  Future<void> playSamples(
    Float32List samples, {
    int sampleRate = 48000,
  }) async {
    playSamplesCount++;
    if (failPlayback) throw StateError('simulated speaker failure');
  }

  @override
  Future<void> playTestTone({
    int frequencyHz = 1000,
    Duration duration = const Duration(milliseconds: 500),
  }) async {
    testToneCount++;
    final sampleCount =
        48000 * duration.inMicroseconds ~/ Duration.microsecondsPerSecond;
    final controller = _controller;
    if (controller != null && !controller.isClosed) {
      lastToneHadListener = controller.hasListener;
      controller.add(
        Float32List.fromList([
          for (var index = 0; index < sampleCount; index++)
            0.1 * math.sin(2 * math.pi * frequencyHz * index / 48000),
        ]),
      );
    }
  }

  @override
  Future<void> setOutputVolume(double volume) async {}

  @override
  Future<void> startCapture({String? inputDeviceId}) async {
    if (!microphonePermissionGranted) {
      throw StateError('Microphone permission was denied');
    }
    startCaptureCount++;
    _controller ??= StreamController<Float32List>.broadcast(sync: true);
    _isCapturing = true;
  }

  @override
  Future<void> stopCapture() async {
    stopCaptureCount++;
    _isCapturing = false;
    final controller = _controller;
    _controller = null;
    if (controller != null && !controller.isClosed) {
      await controller.close();
    }
  }

  @override
  Future<void> stopPlayback() async {}
}
