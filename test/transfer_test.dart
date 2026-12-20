import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:sound_modem/protocol/crc.dart';
import 'package:sound_modem/protocol/frame.dart';
import 'package:sound_modem/protocol/transfer.dart';
import 'package:sound_modem/simulation/audio_transfer_link.dart';
import 'package:sound_modem/simulation/transfer_link.dart';

void main() {
  const sender = ReliableTransferSender();

  test('Metadata round-trips UTF-8 fields and enforces the transfer limit', () {
    final metadata = TransferMetadata(
      kind: TransferContentKind.file,
      name: 'café.bin',
      mimeType: 'application/octet-stream',
      originalSize: 12,
      transmittedSize: 12,
      packetCount: 1,
      checksum: 0x12345678,
      chunkSize: transferChunkSize,
      isCompressed: false,
    );

    final decoded = TransferMetadata.decode(metadata.encode());
    expect(decoded.name, metadata.name);
    expect(decoded.mimeType, metadata.mimeType);
    expect(decoded.checksum, metadata.checksum);
    expect(
      () => TransferMetadata(
        kind: TransferContentKind.file,
        name: '',
        mimeType: '',
        originalSize: maxTransferBytes + 1,
        transmittedSize: maxTransferBytes + 1,
        packetCount: 1,
        checksum: 0,
        chunkSize: transferChunkSize,
        isCompressed: false,
      ),
      throwsRangeError,
    );
  });

  test(
    'Two-way transfer retries loss and verifies an exact 100 KB payload',
    () async {
      final random = Random(2026);
      final payload = List<int>.generate(
        maxTransferBytes,
        (_) => random.nextInt(256),
      );
      final receiver = TransferReceiver();
      var losses = 0;
      final link = SimulatedTransferLink(
        receiver: receiver,
        dropFrame: (frame, _) {
          if (frame.type == FrameType.data &&
              frame.sequence == 2 &&
              losses < 2) {
            losses++;
            return true;
          }
          return false;
        },
      );
      var progressUpdates = 0;
      TransferProgress? lastProgress;

      final result = await sender.send(
        payload,
        link: link,
        kind: TransferContentKind.file,
        name: 'large.bin',
        sessionId: 0x10203040,
        responseTimeout: const Duration(milliseconds: 5),
        onProgress: (progress) {
          progressUpdates++;
          lastProgress = progress;
        },
      );

      expect(result.status, TransferStatus.completed);
      expect(result.checksumVerified, isTrue);
      expect(result.packetCount, 100);
      expect(result.acknowledgedPackets, 100);
      expect(result.resentPackets, greaterThanOrEqualTo(2));
      expect(result.compressed, isFalse);
      expect(receiver.status, ReceiverStatus.completed);
      expect(receiver.receipt!.metadata.name, 'large.bin');
      expect(receiver.receipt!.payload, payload);
      expect(progressUpdates, 100);
      expect(lastProgress!.failedPackets, greaterThanOrEqualTo(2));
      expect(lastProgress!.resentPackets, greaterThanOrEqualTo(2));
      expect(link.modeChanges, contains(TransferMode.safe));
    },
  );

  test(
    'Two-way 100 KiB transfer verifies exact bytes through noisy MFSK packets',
    () async {
      final random = Random(2026);
      final payload = List<int>.generate(
        maxTransferBytes,
        (_) => random.nextInt(256),
      );
      final receiver = TransferReceiver();
      var firstDataPacketDropped = false;
      final link = SimulatedAudioTransferLink(
        receiver: receiver,
        snrDb: 18,
        randomSeed: 2026,
        dropFrame: (frame, _) {
          if (frame.type == FrameType.data && !firstDataPacketDropped) {
            firstDataPacketDropped = true;
            return true;
          }
          return false;
        },
      );

      final result = await sender.send(
        payload,
        link: link,
        kind: TransferContentKind.file,
        name: 'audio-test.bin',
        sessionId: 0x10203040,
        responseTimeout: const Duration(milliseconds: 5),
      );

      expect(result.status, TransferStatus.completed);
      expect(result.checksumVerified, isTrue);
      expect(result.packetCount, 100);
      expect(result.acknowledgedPackets, 100);
      expect(receiver.status, ReceiverStatus.completed);
      expect(receiver.receipt!.payload, payload);
      expect(firstDataPacketDropped, isTrue);
      expect(result.resentPackets, greaterThan(0));
      expect(link.droppedTransmissions, 1);
      expect(link.corruptedTransmissions, 0);
      expect(link.simulatedAirtime, greaterThan(Duration.zero));
    },
  );

  test(
    'One-way audio fallback completes only as unconfirmed at the sender',
    () async {
      final receiver = TransferReceiver();
      final payload = List<int>.generate(256, (index) => (index * 97) & 0xFF);
      final link = SimulatedAudioTransferLink(
        receiver: receiver,
        returnChannelAvailable: false,
        randomSeed: 11,
      );

      final result = await sender.send(
        payload,
        link: link,
        kind: TransferContentKind.text,
        mimeType: 'text/plain',
        oneWayCopies: 3,
        sessionId: 55,
        responseTimeout: const Duration(milliseconds: 1),
      );

      expect(result.status, TransferStatus.sentUnconfirmed);
      expect(result.checksumVerified, isFalse);
      expect(result.timeouts, greaterThan(0));
      expect(receiver.status, ReceiverStatus.completed);
      expect(receiver.receipt!.payload, payload);
      expect(link.simulatedAirtime, greaterThan(Duration.zero));
    },
  );

  test(
    'No return channel falls back to repeated, unconfirmed Safe-mode frames',
    () async {
      final receiver = TransferReceiver();
      var firstDataPacketDropped = false;
      final link = SimulatedTransferLink(
        receiver: receiver,
        returnChannelAvailable: false,
        dropFrame: (frame, _) {
          if (frame.type == FrameType.data && !firstDataPacketDropped) {
            firstDataPacketDropped = true;
            return true;
          }
          return false;
        },
      );
      final payload = List<int>.filled(5000, 0x55);

      final result = await sender.send(
        payload,
        link: link,
        kind: TransferContentKind.text,
        mimeType: 'text/plain',
        oneWayCopies: 3,
        sessionId: 45,
        responseTimeout: const Duration(milliseconds: 1),
      );

      expect(result.status, TransferStatus.sentUnconfirmed);
      expect(result.checksumVerified, isFalse);
      expect(result.bytesTransferred, payload.length);
      expect(result.compressed, isTrue);
      expect(firstDataPacketDropped, isTrue);
      expect(link.currentMode, TransferMode.safe);
      expect(receiver.status, ReceiverStatus.completed);
      expect(receiver.receipt!.payload, payload);
      expect(
        link.transmittedFrames.where((frame) => frame.type == FrameType.end),
        hasLength(3),
      );
    },
  );

  test('Cancellation sends a cancel frame and never returns success', () async {
    final receiver = TransferReceiver();
    final link = SimulatedTransferLink(receiver: receiver);
    final cancellation = TransferCancellation();
    final payload = List<int>.generate(5000, (index) => (index * 73) & 0xFF);

    final result = await sender.send(
      payload,
      link: link,
      cancellation: cancellation,
      sessionId: 99,
      responseTimeout: const Duration(milliseconds: 5),
      onProgress: (_) => cancellation.cancel(),
    );

    expect(result.status, TransferStatus.cancelled);
    expect(result.checksumVerified, isFalse);
    expect(receiver.status, ReceiverStatus.cancelled);
    expect(
      link.transmittedFrames.any((frame) => frame.type == FrameType.cancel),
      isTrue,
    );
    expect(receiver.receipt, isNull);
  });

  test(
    'Zero-byte transfers still require and pass final checksum verification',
    () async {
      final receiver = TransferReceiver();
      final link = SimulatedTransferLink(receiver: receiver);

      final result = await sender.send(
        const [],
        link: link,
        sessionId: 7,
        responseTimeout: const Duration(milliseconds: 5),
      );

      expect(result.status, TransferStatus.completed);
      expect(result.checksumVerified, isTrue);
      expect(result.packetCount, 0);
      expect(receiver.receipt!.payload, isEmpty);
    },
  );

  test(
    'One-way cancellation after END is reported as unconfirmed, not aborted',
    () async {
      final cancellation = TransferCancellation();
      final receiver = TransferReceiver();
      final link = SimulatedTransferLink(
        receiver: receiver,
        returnChannelAvailable: false,
        dropFrame: (frame, _) {
          if (frame.type == FrameType.end) cancellation.cancel();
          return false;
        },
      );

      final result = await sender.send(
        [1, 2, 3],
        link: link,
        cancellation: cancellation,
        oneWayCopies: 3,
        sessionId: 8,
        responseTimeout: const Duration(milliseconds: 1),
      );

      expect(result.status, TransferStatus.sentUnconfirmed);
      expect(result.checksumVerified, isFalse);
      expect(receiver.status, ReceiverStatus.completed);
      expect(
        link.transmittedFrames.any((frame) => frame.type == FrameType.cancel),
        isFalse,
      );
    },
  );

  test('Receiver rejects incomplete and checksum-mismatched transfers', () {
    final receiver = TransferReceiver();
    const session = 123;
    final hello = SoundFrame(
      type: FrameType.hello,
      sequence: 0,
      payload: [0, 0, 0, session],
    );
    expect(receiver.handleFrame(hello).type, FrameType.acknowledgement);
    final payload = [1, 2];
    final metadata = TransferMetadata(
      kind: TransferContentKind.file,
      name: 'bad.bin',
      mimeType: 'application/octet-stream',
      originalSize: payload.length,
      transmittedSize: payload.length,
      packetCount: 1,
      checksum: Crc.crc32Ieee(payload),
      chunkSize: transferChunkSize,
      isCompressed: false,
    );
    final metadataFrame = SoundFrame(
      type: FrameType.metadata,
      sequence: 0,
      payload: [0, 0, 0, session, ...metadata.encode()],
    );
    expect(receiver.handleFrame(metadataFrame).type, FrameType.acknowledgement);
    final end = SoundFrame(
      type: FrameType.end,
      sequence: 1,
      payload: [0, 0, 0, session, ..._uint32(metadata.checksum)],
    );
    expect(receiver.handleFrame(end).type, FrameType.negativeAcknowledgement);
    expect(receiver.status, ReceiverStatus.receiving);

    final corruptedData = SoundFrame(
      type: FrameType.data,
      sequence: 0,
      payload: [0, 0, 0, session, 0, 0, 0, 0, 1, 3],
    );
    expect(receiver.handleFrame(corruptedData).type, FrameType.acknowledgement);
    expect(receiver.handleFrame(end).type, FrameType.negativeAcknowledgement);
    expect(receiver.status, ReceiverStatus.failed);
    expect(receiver.receipt, isNull);
  });

  test(
    'Adaptive mode backs off after errors and steps up after clean packets',
    () {
      final controller = AdaptiveModeController(TransferMode.normal);

      controller.recordPacketResult(succeeded: false);
      expect(controller.mode, TransferMode.normal);
      controller.recordPacketResult(succeeded: false);
      expect(controller.mode, TransferMode.safe);
      for (var index = 0; index < 10; index++) {
        controller.recordPacketResult(succeeded: true);
      }
      expect(controller.mode, TransferMode.normal);
    },
  );

  test(
    'Invalid packet data and missing response without fallback fail clearly',
    () async {
      final receiver = TransferReceiver();
      final link = SimulatedTransferLink(
        receiver: receiver,
        returnChannelAvailable: false,
      );
      await expectLater(
        sender.send(
          [256],
          link: link,
          responseTimeout: const Duration(milliseconds: 1),
        ),
        throwsRangeError,
      );
      await expectLater(
        sender.send(
          [1],
          link: link,
          allowOneWayFallback: false,
          maxRetries: 0,
          responseTimeout: const Duration(milliseconds: 1),
        ),
        throwsA(isA<TransferException>()),
      );
    },
  );
}

List<int> _uint32(int value) => [
  (value >> 24) & 0xFF,
  (value >> 16) & 0xFF,
  (value >> 8) & 0xFF,
  value & 0xFF,
];
