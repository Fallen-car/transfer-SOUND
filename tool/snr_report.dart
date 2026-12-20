import 'dart:io';

import 'package:sound_modem/dsp/mfsk.dart';
import 'package:sound_modem/protocol/frame.dart';
import 'package:sound_modem/protocol/reed_solomon.dart';
import 'package:sound_modem/simulation/acoustic_channel.dart';

void main() {
  const sampleRate = MfsKModem.defaultSampleRate;
  const trialsPerScenario = 5;
  const normalFifteenDbTrials = 100;
  const snrLevels = [0, 5, 10, 15, 20];
  const modem = MfsKModem();
  const fec = ReedSolomonCodec();
  final rows = <String>[];

  for (final mode in MfsKMode.values) {
    for (final snr in snrLevels) {
      final trials = mode == MfsKMode.normal && snr == 15
          ? normalFifteenDbTrials
          : trialsPerScenario;
      var successes = 0;
      var bitErrors = 0;
      var totalBits = 0;
      var totalSamples = 0;
      for (var trial = 0; trial < trials; trial++) {
        final payload = List<int>.generate(
          32,
          (index) => (index * 37 + trial * 53 + snr) & 0xFF,
        );
        final frame = SoundFrame(
          type: FrameType.data,
          sequence: trial,
          payload: payload,
        );
        final frameBytes = frame.encode();
        final encoded = fec.encode(frameBytes);
        final waveform = modem.modulate(encoded, mode);
        final channel = AcousticChannel.apply(
          waveform,
          snrDb: snr.toDouble(),
          volume: 0.55,
          echoDelaySamples: sampleRate ~/ 50,
          echoGain: 0.04,
          clockDriftPpm: 120,
          leadingSilenceSamples: 137,
          randomSeed: 10000 + mode.index * 1000 + snr * 10 + trial,
        );
        totalSamples += waveform.length;
        totalBits += encoded.length * 8;
        try {
          final received = modem.demodulate(
            channel,
            mode,
            expectedByteLength: encoded.length,
          );
          bitErrors += _countBitErrors(encoded, received);
          final decodedFrameBytes = fec.decode(
            received,
            originalLength: frameBytes.length,
          );
          final decodedFrame = SoundFrame.decode(decodedFrameBytes);
          if (decodedFrame.sequence == trial &&
              _sameBytes(decodedFrame.payload, payload)) {
            successes++;
          }
        } on FormatException {
          bitErrors += encoded.length * 8;
        }
      }

      final ber = bitErrors / totalBits;
      final goodput = 32 * 8 * sampleRate * trials / totalSamples;
      rows.add(
        '| ${mode.name} | $snr | $trials | ${ber.toStringAsFixed(6)} | '
        '$successes/$trials (${(100 * successes / trials).toStringAsFixed(1)}%) | '
        '${mode.rawBitRate(sampleRate).toStringAsFixed(0)} | '
        '${goodput.toStringAsFixed(1)} |',
      );
    }
  }

  stdout.writeln(
    '| Mode | SNR dB | Trials | Raw coded BER | Intact packets | '
    'Nominal raw bit/s | Payload goodput bit/s |',
  );
  stdout.writeln('| --- | ---: | ---: | ---: | ---: | ---: | ---: |');
  for (final row in rows) {
    stdout.writeln(row);
  }
}

int _countBitErrors(List<int> expected, List<int> actual) {
  if (expected.length != actual.length) return expected.length * 8;
  var errors = 0;
  for (var index = 0; index < expected.length; index++) {
    var difference = expected[index] ^ actual[index];
    while (difference != 0) {
      errors++;
      difference &= difference - 1;
    }
  }
  return errors;
}

bool _sameBytes(List<int> first, List<int> second) {
  if (first.length != second.length) return false;
  for (var index = 0; index < first.length; index++) {
    if (first[index] != second[index]) return false;
  }
  return true;
}
