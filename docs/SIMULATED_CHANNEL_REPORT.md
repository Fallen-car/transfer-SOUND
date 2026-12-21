# Simulated Acoustic Channel Report

- Historical M2 report. It records the earlier 4-FSK, RS(255,223) design.
  Current implementation uses 4-FSK for Safe/Normal, 8-FSK for Fast,
  interleaved RS(96,64), and three repeated Safe-mode header copies.
- Date: 2026-12-20
- Implementation stage: M2 core modem
Result type: deterministic software simulation; **not** a real speaker/microphone
measurement.

## P1 seeded randomized headless stress (2026-12-21)

`dart run tool/p1_stress_report.dart` is a Flutter-free, seeded harness. It
creates a 48-byte protocol payload, applies CRC-16, Reed-Solomon RS(255,223),
MFSK modulation, and a real 48 kHz mono 16-bit PCM WAV-buffer round-trip. It
then applies randomized channel parameters, demodulates, corrects FEC, validates
the frame CRC and payload, and reports raw coded BER and intact packet success.

The harness uses seed `20261221`, 20 trials per scenario, and these randomized
parameters:

- SNR: 0, 5, 10, 15, and 20 dB.
- Volume: 0.35 to 0.80.
- Echo delay: 0 to 50 ms.
- Echo gain: 0 to 0.08.
- Clock drift: -2,500 to +2,500 ppm.
- Leading silence: 0 to 500 samples.

| Mode | SNR dB | Trials | Raw coded BER | Intact packets |
| --- | ---: | ---: | ---: | ---: |
| Safe | 0 | 20 | 0.000931 | 20/20 (100.0%) |
| Safe | 5 | 20 | 0.001005 | 20/20 (100.0%) |
| Safe | 10 | 20 | 0.001201 | 20/20 (100.0%) |
| Safe | 15 | 20 | 0.002255 | 20/20 (100.0%) |
| Safe | 20 | 20 | 0.051471 | 19/20 (95.0%) |
| Normal | 0 | 20 | 0.002083 | 20/20 (100.0%) |
| Normal | 5 | 20 | 0.003775 | 20/20 (100.0%) |
| Normal | 10 | 20 | 0.002426 | 20/20 (100.0%) |
| Normal | 15 | 20 | 0.004828 | 20/20 (100.0%) |
| Normal | 20 | 20 | 0.004559 | 20/20 (100.0%) |
| Fast | 0 | 20 | 0.051225 | 19/20 (95.0%) |
| Fast | 5 | 20 | 0.002010 | 20/20 (100.0%) |
| Fast | 10 | 20 | 0.002990 | 20/20 (100.0%) |
| Fast | 15 | 20 | 0.001887 | 20/20 (100.0%) |
| Fast | 20 | 20 | 0.003284 | 20/20 (100.0%) |

The first stress run found that negative clock drift could reject a valid frame
before the timing pilots were decoded. The demodulator now allows the declared
2,500 ppm drift margin at the nominal frame-length check. A focused
`Timing pilots tolerate substantial negative clock drift` test and the rerun
above passed. These are software-only seeded results; they are not real
speaker/microphone acceptance evidence.

## P2 seeded 100 KiB transfer stress (2026-12-21)

`dart run tool/p2_transfer_report.dart` sends a deterministic random 102,400-byte
payload through `ReliableTransferSender`, `SimulatedAudioTransferLink`, the
audio packet codec, and the deterministic acoustic channel. Each trial
deliberately drops three data-frame attempts and one ACK response, then requires
the receiver to reconstruct the exact payload and verify its final CRC-32.

The harness uses seed `20261221`, 18 dB SNR, 0.6 volume, 1 ms echo at 0.04
gain, +120 ppm clock drift, and 137 leading silent samples.

| Trial | Result | Exact bytes | CRC-32 | ACKed | Resent | Dropped | Decode failures | Airtime s |
| ---: | --- | --- | --- | ---: | ---: | ---: | ---: | ---: |
| 0 | completed | yes | yes | 100 | 4 | 4 | 0 | 1118.99 |
| 1 | completed | yes | yes | 100 | 4 | 4 | 0 | 1118.99 |
| 2 | completed | yes | yes | 100 | 4 | 4 | 0 | 1169.15 |
| 3 | completed | yes | yes | 100 | 4 | 4 | 0 | 1118.99 |
| 4 | completed | yes | yes | 100 | 4 | 4 | 0 | 1157.16 |

Summary: 5/5 completed, 5/5 final CRC-32 verified, 20 resends, 20 deliberate
drops, zero decoder failures, and 5,683.29 s of generated two-way airtime.
The airtime is based on generated sample counts, not wall-clock playback or
physical device latency. This validates the software retry path only.

## What was measured

The Dart simulator sent a 32-byte payload in a versioned data frame, applied
CRC-16 framing and Reed-Solomon (255,223) coding, generated audible MFSK samples
at 48 kHz, passed them through the simulated acoustic channel, decoded and
corrected the codeword, then required both the frame CRC and payload to match.

Channel settings for every scenario:

- Additive white Gaussian noise at the listed SNR.
- Playback volume multiplier: 0.55.
- A delayed room-echo component at 20 ms with gain 0.04.
- Sample-clock drift: +120 ppm.
- 137 leading silent samples before each signal.
- Fixed per-trial random seeds for repeatability.
- 5 trials per mode/SNR pair, except Normal at 15 dB, which used 100 trials.

The `Raw coded BER` column is the bit error rate in the received Reed-Solomon
codeword **before** correction. A failed preamble/frame decode counts as all
codeword bits incorrect. Intact packets count only when Reed-Solomon decoding,
frame CRC validation, sequence number, and the complete payload all match.

## Results

| Mode | SNR dB | Trials | Raw coded BER | Intact packets | Nominal raw bit/s | Payload goodput bit/s |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Safe | 0 | 5 | 0.000000 | 5/5 (100.0%) | 100 | 11.6 |
| Safe | 5 | 5 | 0.000000 | 5/5 (100.0%) | 100 | 11.6 |
| Safe | 10 | 5 | 0.000000 | 5/5 (100.0%) | 100 | 11.6 |
| Safe | 15 | 5 | 0.000000 | 5/5 (100.0%) | 100 | 11.6 |
| Safe | 20 | 5 | 0.000000 | 5/5 (100.0%) | 100 | 11.6 |
| Normal | 0 | 5 | 0.003039 | 5/5 (100.0%) | 1,000 | 115.8 |
| Normal | 5 | 5 | 0.001471 | 5/5 (100.0%) | 1,000 | 115.8 |
| Normal | 10 | 5 | 0.002647 | 5/5 (100.0%) | 1,000 | 115.8 |
| Normal | 15 | 100 | 0.001088 | 100/100 (100.0%) | 1,000 | 115.8 |
| Normal | 20 | 5 | 0.000294 | 5/5 (100.0%) | 1,000 | 115.8 |
| Fast | 0 | 5 | 0.004020 | 5/5 (100.0%) | 2,000 | 231.7 |
| Fast | 5 | 5 | 0.001961 | 5/5 (100.0%) | 2,000 | 231.7 |
| Fast | 10 | 5 | 0.001471 | 5/5 (100.0%) | 2,000 | 231.7 |
| Fast | 15 | 5 | 0.000882 | 5/5 (100.0%) | 2,000 | 231.7 |
| Fast | 20 | 5 | 0.001863 | 5/5 (100.0%) | 2,000 | 231.7 |

The nominal rates are derived from two bits per 4-FSK symbol and the chosen
symbol durations; they are not measured hardware rates. Safe, Normal, and Fast
are within the SRS's respective **raw** target ranges. Payload goodput is
measured from the complete generated waveform, including the frame, FEC,
preamble/sync, timing pilots, and one-symbol guard; it excludes ACK turns and
retry delays.

At Normal / 15 dB, the simulator observed 100 intact packets in 100 deterministic
trials. This satisfies the current software acceptance check, but it does not
prove performance across different acoustic devices, rooms, or independently
sampled conditions. Other table cells have only five trials and should be
treated as exploratory.

## End-to-end two-way transfer through generated audio

`dart run tool\audio_transfer_report.dart` transfers a deterministic random
102,400-byte file through `ReliableTransferSender`, `AudioPacketCodec`, and the
simulated acoustic channel for every request and ACK. The receiver reconstructs
the exact bytes and verifies the final CRC-32.

- Channel: 18 dB SNR, 0.6 volume, 1 ms echo delay at gain 0.04, +120 ppm clock
  drift, 137 leading silent samples, deterministic noise seed.
- Data: 100 packets; the first attempt for one DATA packet was deliberately
  dropped and retried.
- Result: completed with final checksum verified; 100 packets acknowledged,
  one resend, zero decoder failures. Adaptive mode used Normal and then Fast.
- Summed generated two-way waveform airtime: 1,102.17 s.
- Payload goodput over that generated airtime: 743.3 bit/s.

The airtime sum includes the audio packet headers, RS coding, silent guards,
ACKs, and retransmission. It is computed from generated sample counts, not a
wall-clock playback, and does not include physical device latency or operating
system buffering. This validates the software path only; it is not a real-world
throughput or reliability claim.

## Modulation parameters

| Mode | 4-FSK tones (Hz) | Symbol duration | Nominal raw rate at 48 kHz |
| --- | --- | ---: | ---: |
| Safe | 1,500 / 1,750 / 2,000 / 2,250 | 20 ms | 100 bit/s |
| Normal | 1,500 / 2,000 / 2,500 / 3,000 | 2 ms | 1,000 bit/s |
| Fast | 1,500 / 2,500 / 3,500 / 4,500 | 1 ms | 2,000 bit/s |

The frame uses a 16-symbol preamble, an 8-symbol sync word, and a 4-symbol
timing pilot after each 64 payload symbols. The timing pilots limit accumulated
symbol-clock error; the demodulator searches for the initial sync for up to two
seconds.

## Limits and next checks

- The simulation does not model every speaker/microphone frequency response,
  nonlinear clipping, device AGC, operating-system audio buffering, or
  real-room impulse response.
- The 100 KB end-to-end transfer is now measured only through generated audio
  samples in a deterministic simulator. Physical ACK/retry behavior, final
  checksum performance, and throughput remain unmeasured.
- The table's per-packet rates are for 32-byte payloads; the separate 100 KiB
  result includes whole-transfer overhead but is still simulated. Do not
  extrapolate either result as a hardware guarantee.
- Real Android, Windows, and Linux microphone/speaker tests are still required.
- Re-run with more trials and recorded hardware captures before making stronger
  reliability claims.
