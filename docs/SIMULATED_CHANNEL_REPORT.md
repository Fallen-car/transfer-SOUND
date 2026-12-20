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
- A 100 KB end-to-end file transfer, ACK/retry behavior, and final transfer
  checksum have not yet been measured; those are M3 work.
- Throughput above is simulated, coded-frame payload goodput for a 32-byte test
  payload, not a 100 KB real-world measurement. Do not extrapolate it as a
  hardware guarantee.
- Real Android, Windows, and Linux microphone/speaker tests are still required.
- Re-run with more trials and recorded hardware captures before making stronger
  reliability claims.
