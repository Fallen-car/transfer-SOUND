import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sound_modem/app.dart';
import 'package:sound_modem/audio/audio_adapter.dart';
import 'package:sound_modem/protocol/transfer.dart'
    as protocol
    show maxTransferBytes, TransferContentKind, TransferMode, TransferStatus;
import 'package:sound_modem/screens/history_screen.dart';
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
    expect(find.text('AUDIO LINK NOT CONNECTED'), findsOneWidget);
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
    expect(startButton.onPressed, isNull);
    expect(find.text('AUDIO LINK NOT READY'), findsOneWidget);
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
    await tester.tap(find.text('START LISTENING'));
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
    expect(find.textContaining('dBFS'), findsOneWidget);
    expect(find.text('STOP LISTENING'), findsOneWidget);

    final toggleButton = find.byKey(
      const ValueKey<String>('receive-listening-toggle'),
    );
    await tester.ensureVisible(toggleButton);
    final stopButton = tester.widget<FilledButton>(toggleButton);
    expect(stopButton.onPressed, isNotNull);
    await tester.tap(toggleButton);
    await tester.pumpAndSettle();
    expect(audio.stopCaptureCount, 1);
    expect(audio.isCapturing, isFalse);
    expect(find.text('MICROPHONE IDLE'), findsOneWidget);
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
      await tester.tap(find.text('START LISTENING'));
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
        home: SendScreen(pickFile: () async => selectedFiles.removeAt(0)),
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
  bool lastToneHadListener = false;
  bool microphonePermissionGranted = true;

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
  }) async {}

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
