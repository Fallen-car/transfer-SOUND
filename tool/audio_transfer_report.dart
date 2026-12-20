import 'dart:io';
import 'dart:math';

import 'package:sound_modem/protocol/frame.dart';
import 'package:sound_modem/protocol/transfer.dart';
import 'package:sound_modem/simulation/audio_transfer_link.dart';

Future<void> main() async {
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

  final result = await const ReliableTransferSender().send(
    payload,
    link: link,
    kind: TransferContentKind.file,
    name: 'audio-test.bin',
    sessionId: 0x10203040,
    responseTimeout: const Duration(milliseconds: 5),
  );
  final received = receiver.receipt?.payload;
  final exact =
      received != null &&
      received.length == payload.length &&
      List<bool>.generate(
        payload.length,
        (index) => received[index] == payload[index],
      ).every((matches) => matches);
  if (result.status != TransferStatus.completed ||
      !result.checksumVerified ||
      !exact) {
    throw StateError('Simulated transfer did not verify the exact payload');
  }

  final airtimeSeconds = link.simulatedAirtime.inMicroseconds / 1000000;
  final goodputBitsPerSecond = payload.length * 8 / airtimeSeconds;
  stdout.writeln('Result: ${result.status.name}, final checksum verified');
  stdout.writeln(
    'Payload: ${payload.length} bytes in ${result.packetCount} data packets',
  );
  stdout.writeln(
    'Acknowledged: ${result.acknowledgedPackets}; resent: '
    '${result.resentPackets}; deliberately dropped: '
    '${link.droppedTransmissions}; decode failures: '
    '${link.corruptedTransmissions}',
  );
  stdout.writeln(
    'Modes: ${link.modeChanges.map((mode) => mode.name).toSet().join(', ')}',
  );
  stdout.writeln(
    'Generated two-way airtime: ${airtimeSeconds.toStringAsFixed(2)} s',
  );
  stdout.writeln(
    'Payload goodput by generated airtime: '
    '${goodputBitsPerSecond.toStringAsFixed(1)} bit/s',
  );
}
