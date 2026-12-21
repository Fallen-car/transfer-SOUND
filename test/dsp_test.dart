import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sound_modem/dsp/mfsk.dart';
import 'package:sound_modem/protocol/frame.dart';
import 'package:sound_modem/protocol/reed_solomon.dart';
import 'package:sound_modem/simulation/acoustic_channel.dart';

void main() {
  const modem = MfsKModem();
  const fec = ReedSolomonCodec();

  test('Each mode uses the intended audible-band raw symbol rate', () {
    expect(MfsKMode.safe.rawBitRate(48000), 100);
    expect(MfsKMode.normal.rawBitRate(48000), 1000);
    expect(MfsKMode.fast.rawBitRate(48000), 2000);
    for (final mode in MfsKMode.values) {
      expect(
        mode.toneFrequenciesHz.every((tone) => tone >= 1000 && tone <= 8000),
        isTrue,
      );
    }
  });

  test('MFSK waveform sample counts match generated waveforms', () {
    const modem = MfsKModem();
    for (final mode in MfsKMode.values) {
      for (final byteLength in [0, 1, 16, 32, 33, 128, 129, 1024]) {
        expect(
          modem.waveformSampleCount(byteLength, mode),
          modem.modulate(List<int>.filled(byteLength, 0), mode).length,
          reason: '${mode.name}, $byteLength bytes',
        );
      }
    }
  });

  test('Preamble locks on a signal arriving at the two-second limit', () {
    final payload = [0x53, 0x4D, 0x01, 0xFF];
    final signal = modem.modulate(payload, MfsKMode.normal);
    final samples = Float32List(signal.length + 2 * MfsKModem.defaultSampleRate)
      ..setRange(
        2 * MfsKModem.defaultSampleRate,
        signal.length + 2 * MfsKModem.defaultSampleRate,
        signal,
      );

    expect(
      modem.demodulate(
        samples,
        MfsKMode.normal,
        expectedByteLength: payload.length,
      ),
      payload,
    );
  });

  test('Timing pilots tolerate substantial clock drift on long frames', () {
    final payload = List<int>.generate(32, (index) => (index * 23 + 5) & 0xFF);
    final frame = SoundFrame(
      type: FrameType.data,
      sequence: 8,
      payload: payload,
    );
    final frameBytes = frame.encode();
    final encoded = fec.encode(frameBytes);
    final waveform = modem.modulate(encoded, MfsKMode.normal);
    final channel = AcousticChannel.apply(
      waveform,
      snrDb: 24,
      volume: 0.6,
      clockDriftPpm: 2500,
      leadingSilenceSamples: 137,
      randomSeed: 98,
    );
    final received = modem.demodulate(
      channel,
      MfsKMode.normal,
      expectedByteLength: encoded.length,
    );

    final decoded = SoundFrame.decode(
      fec.decode(received, originalLength: frameBytes.length),
    );
    expect(decoded.sequence, frame.sequence);
    expect(decoded.payload, payload);
  });

  test('Timing pilots tolerate substantial negative clock drift', () {
    final payload = List<int>.generate(32, (index) => (index * 23 + 5) & 0xFF);
    final frame = SoundFrame(
      type: FrameType.data,
      sequence: 8,
      payload: payload,
    );
    final frameBytes = frame.encode();
    final encoded = fec.encode(frameBytes);
    final waveform = modem.modulate(encoded, MfsKMode.normal);
    final channel = AcousticChannel.apply(
      waveform,
      snrDb: 24,
      volume: 0.6,
      clockDriftPpm: -2500,
      leadingSilenceSamples: 137,
      randomSeed: 98,
    );
    final received = modem.demodulate(
      channel,
      MfsKMode.normal,
      expectedByteLength: encoded.length,
    );

    final decoded = SoundFrame.decode(
      fec.decode(received, originalLength: frameBytes.length),
    );
    expect(decoded.sequence, frame.sequence);
    expect(decoded.payload, payload);
  });

  test('MFSK loopback recovers bytes at 44.1 kHz and 48 kHz', () {
    final payload = List<int>.generate(41, (index) => (index * 71) & 0xFF);
    for (final sampleRate in [44100, 48000]) {
      for (final mode in MfsKMode.values) {
        final samples = modem.modulate(payload, mode, sampleRate: sampleRate);
        final decoded = modem.demodulate(
          samples,
          mode,
          expectedByteLength: payload.length,
          sampleRate: sampleRate,
        );
        expect(decoded, payload, reason: '${mode.name} at $sampleRate Hz');
      }
    }
  });

  test('MFSK estimates channel SNR across modem modes and noise levels', () {
    final payload = List<int>.generate(48, (index) => (index * 29 + 7) & 0xFF);
    for (final targetSnrDb in [5.0, 15.0, 24.0]) {
      for (final mode in MfsKMode.values) {
        final waveform = modem.modulate(payload, mode, amplitude: 0.6);
        final channel = AcousticChannel.apply(
          waveform,
          snrDb: targetSnrDb,
          randomSeed: 137 + mode.index + targetSnrDb.toInt(),
        );
        final result = modem.demodulateDetailed(
          channel,
          mode,
          expectedByteLength: payload.length,
        );

        expect(result.bytes, payload, reason: mode.name);
        expect(
          result.estimatedSnrDb,
          closeTo(targetSnrDb, 6),
          reason: '${mode.name} at $targetSnrDb dB: ${result.estimatedSnrDb}',
        );
      }
    }
  });

  test(
    'Preamble search handles offset, volume change, echo, noise, and drift',
    () {
      final payload = List<int>.generate(
        32,
        (index) => (index * 19 + 3) & 0xFF,
      );
      final encoded = fec.encode(payload);
      for (final mode in MfsKMode.values) {
        final samples = modem.modulate(encoded, mode);
        final channel = AcousticChannel.apply(
          samples,
          snrDb: 24,
          volume: 0.55,
          echoDelaySamples: 96,
          echoGain: 0.04,
          clockDriftPpm: 120,
          leadingSilenceSamples: 137,
          randomSeed: 17,
        );
        final decoded = modem.demodulate(
          channel,
          mode,
          expectedByteLength: encoded.length,
        );
        expect(
          fec.decode(decoded, originalLength: payload.length),
          payload,
          reason: mode.name,
        );
      }
    },
  );

  test('Framing, CRC, FEC, and MFSK preserve packets at 15 dB SNR', () {
    const sampleRate = MfsKModem.defaultSampleRate;
    var successes = 0;
    const trials = 100;
    for (var trial = 0; trial < trials; trial++) {
      final payload = List<int>.generate(
        48,
        (index) => (index * 43 + 11 + trial) & 0xFF,
      );
      final frame = SoundFrame(
        type: FrameType.data,
        sequence: trial,
        payload: payload,
      );
      final frameBytes = frame.encode();
      final encoded = fec.encode(frameBytes);
      final waveform = modem.modulate(encoded, MfsKMode.normal);
      final channel = AcousticChannel.apply(
        waveform,
        snrDb: 15,
        volume: 0.6,
        echoDelaySamples: sampleRate ~/ 1000,
        echoGain: 0.04,
        clockDriftPpm: 120,
        leadingSilenceSamples: 137,
        randomSeed: 2026 + trial,
      );
      try {
        final received = modem.demodulate(
          channel,
          MfsKMode.normal,
          expectedByteLength: encoded.length,
        );
        final decodedFrameBytes = fec.decode(
          received,
          originalLength: frameBytes.length,
        );
        final decodedFrame = SoundFrame.decode(decodedFrameBytes);
        if (decodedFrame.sequence == trial &&
            decodedFrame.payload.length == payload.length &&
            List<bool>.generate(
              payload.length,
              (index) => decodedFrame.payload[index] == payload[index],
            ).every((matches) => matches)) {
          successes++;
        }
      } on FormatException {
        // A damaged packet counts as a failed trial, not a test exception.
      }
    }

    expect(successes / trials, greaterThanOrEqualTo(0.95));
  });

  test(
    'Demodulator rejects missing sync, truncated frames, and bad sample rates',
    () {
      expect(
        () => modem.demodulate(
          Float32List(100000),
          MfsKMode.normal,
          expectedByteLength: 4,
        ),
        throwsFormatException,
      );
      expect(
        () => modem.demodulate([0, 0], MfsKMode.normal, expectedByteLength: 4),
        throwsFormatException,
      );
      expect(
        () => modem.modulate([1], MfsKMode.normal, sampleRate: 32000),
        throwsRangeError,
      );
      expect(
        () => modem.modulate([1], MfsKMode.normal, amplitude: 1.1),
        throwsRangeError,
      );
    },
  );
}
