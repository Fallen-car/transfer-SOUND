import 'package:flutter_test/flutter_test.dart';
import 'package:sound_modem/audio/audio_packet_codec.dart';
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

  test('Audio packet rejects truncated or invalid audio', () {
    expect(() => codec.decode([0, 0, 0]), throwsFormatException);
    expect(
      () => codec.decode(List<double>.filled(48000, 0)),
      throwsFormatException,
    );
  });
}
