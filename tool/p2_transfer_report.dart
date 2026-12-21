import 'dart:io';
import 'dart:math';

import 'package:sound_modem/protocol/frame.dart';
import 'package:sound_modem/protocol/transfer.dart';
import 'package:sound_modem/simulation/audio_transfer_link.dart';

const _trials = 5;

void main() async {
  const sender = ReliableTransferSender();
  final random = Random(20261221);
  var completed = 0;
  var checksumVerified = 0;
  var totalResends = 0;
  var totalDropped = 0;
  var totalDecodeFailures = 0;
  var totalAirtimeMicros = 0;

  stdout.writeln(
    'P2 seeded 100 KiB transfer stress '
    '(seed 20261221, $_trials trials)',
  );
  stdout.writeln(
    'Channel: 18 dB SNR, 0.6 volume, 1 ms echo, 120 ppm drift, '
    '137 leading samples. Each trial drops three data-frame attempts and '
    'one ACK response.',
  );
  stdout.writeln();
  stdout.writeln(
    '| Trial | Result | Exact bytes | CRC-32 | ACKed | Resent | '
    'Dropped | Decode failures | Airtime s |',
  );
  stdout.writeln(
    '| ---: | --- | --- | --- | ---: | ---: | ---: | ---: | ---: |',
  );

  for (var trial = 0; trial < _trials; trial++) {
    final payload = List<int>.generate(
      maxTransferBytes,
      (_) => random.nextInt(256),
    );
    final receiver = TransferReceiver();
    final droppedDataSequences = <int>{
      for (var index = 0; index < 3; index++) random.nextInt(100),
    };
    final droppedDataOnce = <int>{};
    var droppedAckOnce = false;
    final link = SimulatedAudioTransferLink(
      receiver: receiver,
      snrDb: 18,
      volume: 0.6,
      echoDelaySamples: 48,
      echoGain: 0.04,
      clockDriftPpm: 120,
      leadingSilenceSamples: 137,
      randomSeed: 20261221 + trial,
      dropFrame: (frame, _) {
        if (frame.type == FrameType.data &&
            droppedDataSequences.contains(frame.sequence) &&
            !droppedDataOnce.contains(frame.sequence)) {
          droppedDataOnce.add(frame.sequence);
          return true;
        }
        return false;
      },
      dropResponse: (frame, _) {
        if (frame.type == FrameType.acknowledgement &&
            frame.sequence == 0 &&
            !droppedAckOnce) {
          droppedAckOnce = true;
          return true;
        }
        return false;
      },
    );

    final result = await sender.send(
      payload,
      link: link,
      kind: TransferContentKind.file,
      name: 'stress-$trial.bin',
      sessionId: 0x10203040 + trial,
      responseTimeout: const Duration(milliseconds: 5),
    );
    final exact =
        result.status == TransferStatus.completed &&
        receiver.receipt?.payload.length == payload.length &&
        _sameBytes(receiver.receipt!.payload, payload);
    final crcVerified =
        result.checksumVerified &&
        receiver.status == ReceiverStatus.completed &&
        receiver.receipt != null;
    if (result.status == TransferStatus.completed) completed++;
    if (crcVerified) checksumVerified++;
    totalResends += result.resentPackets;
    totalDropped += link.droppedTransmissions;
    totalDecodeFailures += link.corruptedTransmissions;
    totalAirtimeMicros += link.simulatedAirtime.inMicroseconds;

    stdout.writeln(
      '| $trial | ${result.status.name} | ${exact ? 'yes' : 'NO'} | '
      '${crcVerified ? 'yes' : 'NO'} | ${result.acknowledgedPackets} | '
      '${result.resentPackets} | ${link.droppedTransmissions} | '
      '${link.corruptedTransmissions} | '
      '${(link.simulatedAirtime.inMicroseconds / 1000000).toStringAsFixed(2)} |',
    );
  }

  stdout.writeln();
  stdout.writeln(
    'Summary: completed $completed/$_trials; CRC-32 verified '
    '$checksumVerified/$_trials; resends $totalResends; '
    'dropped $totalDropped; decode failures $totalDecodeFailures; '
    'generated airtime ${(totalAirtimeMicros / 1000000).toStringAsFixed(2)} s.',
  );
  if (completed != _trials ||
      checksumVerified != _trials ||
      totalDecodeFailures != 0) {
    exitCode = 1;
  }
}

bool _sameBytes(List<int> first, List<int> second) {
  if (first.length != second.length) return false;
  for (var index = 0; index < first.length; index++) {
    if (first[index] != second[index]) return false;
  }
  return true;
}
