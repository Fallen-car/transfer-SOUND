# Simulated Acoustic Channel Report

- Date: 2026-12-20
- Implementation stage: M2 core modem
Result type: deterministic software simulation; **not** a real speaker/microphone
measurement.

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
