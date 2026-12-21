import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:sound_modem/audio/pcm16.dart';
import 'package:sound_modem/dsp/mfsk.dart';
import 'package:sound_modem/protocol/frame.dart';
import 'package:sound_modem/protocol/reed_solomon.dart';
import 'package:sound_modem/simulation/acoustic_channel.dart';

const _trialsPerScenario = 20;
const _snrLevels = [0, 5, 10, 15, 20];

void main() {
  const modem = MfsKModem();
  const fec = ReedSolomonCodec();
  final random = Random(20261221);
  final rows = <String>[];
  final failures = <String>[];

  for (final mode in MfsKMode.values) {
    for (final snr in _snrLevels) {
      var successes = 0;
      var bitErrors = 0;
      var totalBits = 0;
      for (var trial = 0; trial < _trialsPerScenario; trial++) {
        final payload = List<int>.generate(48, (_) => random.nextInt(256));
        final frame = SoundFrame(
          type: FrameType.data,
          sequence: trial,
          payload: payload,
        );
        final frameBytes = frame.encode();
        final encoded = fec.encode(frameBytes);
        final waveform = modem.modulate(encoded, mode);
        final wavBuffer = _encodeWav(waveform);
        final pcmSamples = _decodeWav(wavBuffer);

        final volume = 0.35 + random.nextDouble() * 0.45;
        final echoDelay = random.nextInt(2401);
        final echoGain = random.nextDouble() * 0.08;
        final clockDriftPpm = (random.nextDouble() * 5000) - 2500;
        final leadingSilence = random.nextInt(501);
        final channel = AcousticChannel.apply(
          pcmSamples,
          snrDb: snr.toDouble(),
          volume: volume,
          echoDelaySamples: echoDelay,
          echoGain: echoGain,
          clockDriftPpm: clockDriftPpm,
          leadingSilenceSamples: leadingSilence,
          randomSeed: random.nextInt(0x7FFFFFFF),
        );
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
          } else if (mode == MfsKMode.normal && snr == 15) {
            failures.add(
              'trial $trial: volume ${volume.toStringAsFixed(3)}, '
              'echo $echoDelay samples/${echoGain.toStringAsFixed(3)}, '
              'drift ${clockDriftPpm.toStringAsFixed(0)} ppm, '
              'leading $leadingSilence',
            );
          }
        } on FormatException catch (error) {
          bitErrors += encoded.length * 8;
          if (mode == MfsKMode.normal && snr == 15) {
            failures.add(
              'trial $trial: ${error.message}; '
              'volume ${volume.toStringAsFixed(3)}, '
              'echo $echoDelay samples/${echoGain.toStringAsFixed(3)}, '
              'drift ${clockDriftPpm.toStringAsFixed(0)} ppm, '
              'leading $leadingSilence',
            );
          }
        }
      }
      final ber = bitErrors / totalBits;
      rows.add(
        '| ${mode.name} | $snr | $_trialsPerScenario | '
        '${ber.toStringAsFixed(6)} | '
        '$successes/$_trialsPerScenario '
        '(${(100 * successes / _trialsPerScenario).toStringAsFixed(1)}%) |',
      );
    }
  }

  stdout.writeln(
    'P1 seeded randomized packet stress '
    '(seed 20261221, $_trialsPerScenario trials per scenario)',
  );
  stdout.writeln(
    'Channel: 48 kHz mono PCM16 WAV round-trip, SNR, volume 0.35-0.80, '
    'echo delay 0-50 ms, echo gain 0-0.08, clock drift +/-2,500 ppm, '
    'leading silence 0-500 samples.',
  );
  stdout.writeln();
  stdout.writeln('| Mode | SNR dB | Trials | Raw coded BER | Intact packets |');
  stdout.writeln('| --- | ---: | ---: | ---: | ---: |');
  for (final row in rows) {
    stdout.writeln(row);
  }
  if (failures.isNotEmpty) {
    stdout.writeln();
    stdout.writeln('Normal/15 dB failure cases:');
    for (final failure in failures) {
      stdout.writeln('- $failure');
    }
  }
}

List<int> _encodeWav(Float32List samples) {
  final pcm = Pcm16Codec.encode(samples);
  final dataBytes = pcm.buffer.asUint8List(
    pcm.offsetInBytes,
    pcm.lengthInBytes,
  );
  final bytes = Uint8List(44 + dataBytes.length);
  final view = ByteData.sublistView(bytes);
  view.setUint32(0, 0x52494646, Endian.big);
  view.setUint32(4, 36 + dataBytes.length, Endian.little);
  view.setUint32(8, 0x57415645, Endian.big);
  view.setUint32(12, 0x666D7420, Endian.big);
  view.setUint32(16, 16, Endian.little);
  view.setUint16(20, 1, Endian.little);
  view.setUint16(22, 1, Endian.little);
  view.setUint32(24, MfsKModem.defaultSampleRate, Endian.little);
  view.setUint32(28, MfsKModem.defaultSampleRate * 2, Endian.little);
  view.setUint16(32, 2, Endian.little);
  view.setUint16(34, 16, Endian.little);
  view.setUint32(36, 0x64617461, Endian.big);
  view.setUint32(40, dataBytes.length, Endian.little);
  bytes.setRange(44, bytes.length, dataBytes);
  return bytes;
}

Float32List _decodeWav(List<int> bytes) {
  if (bytes.length < 44) {
    throw const FormatException('WAV buffer is truncated');
  }
  final view = ByteData.sublistView(Uint8List.fromList(bytes));
  if (view.getUint32(0, Endian.big) != 0x52494646 ||
      view.getUint32(8, Endian.big) != 0x57415645 ||
      view.getUint32(12, Endian.big) != 0x666D7420 ||
      view.getUint32(36, Endian.big) != 0x64617461) {
    throw const FormatException('Invalid WAV buffer');
  }
  if (view.getUint16(22, Endian.little) != 1 ||
      view.getUint16(34, Endian.little) != 16 ||
      view.getUint32(24, Endian.little) != MfsKModem.defaultSampleRate) {
    throw const FormatException('Unsupported WAV format');
  }
  final dataLength = view.getUint32(40, Endian.little);
  if (44 + dataLength > bytes.length) {
    throw const FormatException('WAV data is truncated');
  }
  return Pcm16StreamDecoder().decode(bytes.sublist(44, 44 + dataLength));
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
