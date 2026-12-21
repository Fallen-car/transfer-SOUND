import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sound_modem/audio/audio_packet_codec.dart';
import 'package:sound_modem/audio/audio_packet_stream_decoder.dart';
import 'package:sound_modem/dsp/mfsk.dart';
import 'package:sound_modem/protocol/frame.dart';
import 'package:sound_modem/simulation/acoustic_channel.dart';

void main() {
  const codec = AudioPacketCodec();

  test(
    'Audio packet header selects mode and delimits an RS-protected frame',
    () {
      final frame = SoundFrame(
        type: FrameType.data,
        sequence: 17,
        payload: List<int>.generate(48, (index) => (index * 29) & 0xFF),
      );

      for (final mode in MfsKMode.values) {
        final samples = codec.encode(frame, mode);
        final decoded = codec.decode(samples);

        expect(decoded.type, frame.type, reason: mode.name);
        expect(decoded.sequence, frame.sequence, reason: mode.name);
        expect(decoded.payload, frame.payload, reason: mode.name);
      }
    },
  );

  test(
    'Audio packet survives leading silence, noise, echo, and clock drift',
    () {
      final frame = SoundFrame(
        type: FrameType.data,
        sequence: 4,
        payload: List<int>.generate(48, (index) => (index * 31 + 7) & 0xFF),
      );
      final waveform = codec.encode(frame, MfsKMode.normal);
      final channel = AcousticChannel.apply(
        waveform,
        snrDb: 18,
        volume: 0.6,
        echoDelaySamples: MfsKModem.defaultSampleRate ~/ 1000,
        echoGain: 0.04,
        clockDriftPpm: 2500,
        leadingSilenceSamples: 137,
        randomSeed: 41,
      );

      final decoded = codec.decode(channel);

      expect(decoded.sequence, frame.sequence);
      expect(decoded.payload, frame.payload);
    },
  );

  test('Audio packet recovers when one repeated header copy is lost', () {
    final frame = SoundFrame(
      type: FrameType.data,
      sequence: 9,
      payload: List<int>.generate(48, (index) => (index * 31 + 7) & 0xFF),
    );
    final samples = codec.encode(frame, MfsKMode.normal);
    final headerLength = codec.modem.waveformSampleCount(8, MfsKMode.safe);
    samples.setRange(0, headerLength, Float32List(headerLength));

    final decoded = codec.decode(samples);

    expect(decoded.sequence, frame.sequence);
    expect(decoded.payload, frame.payload);
  });

  test('Audio packet decodes a multi-codeword transfer chunk', () {
    final frame = SoundFrame(
      type: FrameType.data,
      sequence: 0,
      payload: List<int>.generate(1032, (index) => (index * 47 + 3) & 0xFF),
    );
    final decoded = codec.decode(codec.encode(frame, MfsKMode.normal));

    expect(decoded.sequence, frame.sequence);
    expect(decoded.payload, frame.payload);
  });

  test('Audio packet spreads a burst through interleaved FEC', () {
    final frame = SoundFrame(
      type: FrameType.data,
      sequence: 0,
      payload: List<int>.generate(1032, (index) => (index * 47 + 3) & 0xFF),
    );
    final samples = codec.encode(frame, MfsKMode.normal);
    final header = codec.decodeHeader(samples);
    final headerLength = codec.modem.waveformSampleCount(8, MfsKMode.safe);
    final bodyStart =
        header.trainingStartSample +
        3 * headerLength +
        MfsKModem.defaultSampleRate * 300 ~/ 1000;
    final burstStart = bodyStart + MfsKModem.defaultSampleRate * 100 ~/ 1000;
    final burstLength = MfsKModem.defaultSampleRate * 100 ~/ 1000;
    final random = Random(2026);
    for (var index = burstStart; index < burstStart + burstLength; index++) {
      samples[index] = random.nextDouble() * 2 - 1;
    }

    final decoded = codec.decode(samples);

    expect(decoded.sequence, frame.sequence);
    expect(decoded.payload, frame.payload);
  });

  test(
    'Audio packet decoder finds consecutive frames from a sample stream',
    () {
      final first = SoundFrame(
        type: FrameType.data,
        sequence: 10,
        payload: List<int>.generate(48, (index) => (index * 13 + 5) & 0xFF),
      );
      final second = SoundFrame(
        type: FrameType.acknowledgement,
        sequence: 11,
        payload: List<int>.generate(8, (index) => (index * 17 + 3) & 0xFF),
      );
      final firstWave = codec.encode(first, MfsKMode.normal);
      final secondWave = codec.encode(second, MfsKMode.safe);
      final joined = Float32List(firstWave.length + secondWave.length)
        ..setRange(0, firstWave.length, firstWave)
        ..setRange(
          firstWave.length,
          firstWave.length + secondWave.length,
          secondWave,
        );

      final firstHeader = codec.decodeHeader(joined);
      expect(
        codec.samplesRequiredForBody(firstHeader),
        lessThanOrEqualTo(joined.length),
      );
      final firstResult = codec.decodeBody(joined, firstHeader);
      expect(firstResult.frame.sequence, first.sequence);

      final remaining = joined.sublist(firstResult.samplesConsumed);
      final secondHeader = codec.decodeHeader(remaining);
      final secondResult = codec.decodeBody(remaining, secondHeader);
      expect(secondResult.frame.type, second.type);
      expect(secondResult.frame.sequence, second.sequence);
      expect(secondResult.frame.payload, second.payload);
    },
  );

  test(
    'Audio packet stream decoder assembles fragmented consecutive frames',
    () {
      final first = SoundFrame(
        type: FrameType.data,
        sequence: 20,
        payload: List<int>.generate(48, (index) => (index * 19 + 7) & 0xFF),
      );
      final second = SoundFrame(
        type: FrameType.acknowledgement,
        sequence: 21,
        payload: List<int>.generate(8, (index) => (index * 23 + 1) & 0xFF),
      );
      final firstWave = codec.encode(first, MfsKMode.normal);
      final secondWave = codec.encode(second, MfsKMode.safe);
      final combined = Float32List(12000 + firstWave.length + secondWave.length)
        ..setRange(12000, 12000 + firstWave.length, firstWave)
        ..setRange(
          12000 + firstWave.length,
          12000 + firstWave.length + secondWave.length,
          secondWave,
        );
      final decoder = AudioPacketStreamDecoder();
      final decoded = <SoundFrame>[];

      for (var start = 0; start < combined.length; start += 4096) {
        final end = (start + 4096).clamp(0, combined.length).toInt();
        decoded.addAll(decoder.addSamples(combined.sublist(start, end)));
      }

      expect(
        decoded.map((frame) => frame.sequence),
        [20, 21],
        reason:
            'rejected=${decoder.rejectedPackets}, last=${decoder.lastError}, '
            'buffered=${decoder.bufferedSampleCount}',
      );
      expect(decoded.last.payload, second.payload);
      expect(decoder.rejectedPackets, 0, reason: decoder.lastError);
      expect(decoder.bufferedSampleCount, lessThan(48000));
    },
  );

  test(
    'Audio packet stream decoder recovers consecutive frames through channel noise',
    () {
      final frames = [
        SoundFrame(
          type: FrameType.data,
          sequence: 22,
          payload: List<int>.generate(48, (index) => (index * 37 + 5) & 0xFF),
        ),
        SoundFrame(
          type: FrameType.acknowledgement,
          sequence: 23,
          payload: List<int>.generate(8, (index) => (index * 41 + 1) & 0xFF),
        ),
      ];
      final waves = frames
          .map((frame) => codec.encode(frame, MfsKMode.normal))
          .toList();
      final joined = Float32List(
        waves.fold(0, (total, wave) => total + wave.length),
      );
      var offset = 0;
      for (final wave in waves) {
        joined.setRange(offset, offset + wave.length, wave);
        offset += wave.length;
      }
      for (final scenario in [
        (snrDb: 15.0, clockDriftPpm: -2500.0, randomSeed: 41),
        (snrDb: 15.0, clockDriftPpm: 2500.0, randomSeed: 73),
        (snrDb: 18.0, clockDriftPpm: 0.0, randomSeed: 97),
        (snrDb: 24.0, clockDriftPpm: 2500.0, randomSeed: 119),
      ]) {
        final channel = AcousticChannel.apply(
          joined,
          snrDb: scenario.snrDb,
          volume: 0.6,
          echoDelaySamples: MfsKModem.defaultSampleRate ~/ 1000,
          echoGain: 0.04,
          clockDriftPpm: scenario.clockDriftPpm,
          leadingSilenceSamples: 137,
          randomSeed: scenario.randomSeed,
        );
        final decoder = AudioPacketStreamDecoder();
        final decoded = <SoundFrame>[];

        for (var start = 0; start < channel.length; start += 4096) {
          final end = (start + 4096).clamp(0, channel.length).toInt();
          decoded.addAll(decoder.addSamples(channel.sublist(start, end)));
        }

        expect(
          decoded.map((frame) => frame.sequence),
          [22, 23],
          reason:
              'scenario=$scenario, rejected=${decoder.rejectedPackets}, '
              'last=${decoder.lastError}',
        );
        expect(decoded.last.payload, frames.last.payload, reason: '$scenario');
      }
    },
  );

  test('Audio packet stream decoder reports an oversized packet', () {
    final frame = SoundFrame(
      type: FrameType.data,
      sequence: 1,
      payload: List<int>.generate(48, (index) => index),
    );
    final decoder = AudioPacketStreamDecoder(
      maxPacketDuration: const Duration(milliseconds: 1),
    );

    decoder.addSamples(codec.encode(frame, MfsKMode.normal));

    expect(decoder.rejectedPackets, 1);
    expect(decoder.lastError, contains('stream limit'));
  });

  test('Audio packet rejects truncated or invalid audio', () {
    expect(() => codec.decode([0, 0, 0]), throwsFormatException);
    expect(
      () => codec.decode(List<double>.filled(48000, 0)),
      throwsFormatException,
    );
  });
}
