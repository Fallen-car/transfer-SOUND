import 'package:flutter_test/flutter_test.dart';
import 'package:sound_modem/simulation/acoustic_channel.dart';

void main() {
  test('Channel noise is deterministic for a fixed seed', () {
    final samples = List<double>.generate(100, (index) => index / 100);
    final first = AcousticChannel.apply(
      samples,
      snrDb: 10,
      randomSeed: 42,
      leadingSilenceSamples: 12,
    );
    final second = AcousticChannel.apply(
      samples,
      snrDb: 10,
      randomSeed: 42,
      leadingSilenceSamples: 12,
    );

    expect(first, second);
    expect(first, hasLength(samples.length + 12));
  });

  test('Channel models volume, echo, clock drift, and packet loss', () {
    final samples = List<double>.filled(1000, 0.2);
    final changed = AcousticChannel.apply(
      samples,
      snrDb: 60,
      volume: 0.5,
      echoDelaySamples: 10,
      echoGain: 0.25,
      clockDriftPpm: 1000,
      leadingSilenceSamples: 8,
      randomSeed: 1,
    );
    expect(changed, hasLength(1000 + 1 + 8));
    expect(changed.first, closeTo(0, 0.02));
    expect(changed[20], closeTo(0.125, 0.02));

    final packets = List<int>.generate(100, (index) => index);
    final dropped = AcousticChannel.dropPackets(
      packets,
      lossProbability: 0.25,
      randomSeed: 77,
    );
    expect(dropped.length, inInclusiveRange(60, 90));
    expect(
      AcousticChannel.dropPackets(packets, lossProbability: 0, randomSeed: 77),
      packets,
    );
    expect(
      AcousticChannel.dropPackets(packets, lossProbability: 1, randomSeed: 77),
      isEmpty,
    );
  });

  test('Channel rejects invalid physical parameters', () {
    expect(
      () => AcousticChannel.apply([], snrDb: double.nan),
      throwsArgumentError,
    );
    expect(() => AcousticChannel.apply([], snrDb: 61), throwsRangeError);
    expect(
      () => AcousticChannel.apply([], snrDb: 10, volume: 1.1),
      throwsRangeError,
    );
    expect(
      () => AcousticChannel.apply([], snrDb: 10, echoDelaySamples: -1),
      throwsRangeError,
    );
    expect(
      () => AcousticChannel.dropPackets(
        const [],
        lossProbability: 1.1,
        randomSeed: 1,
      ),
      throwsRangeError,
    );
  });
}
