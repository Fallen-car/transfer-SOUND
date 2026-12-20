# Known Issues and Verification Gaps

- **No hardware verification:** microphone capture, speaker playback, runtime
  permission prompts, device switching, calibration accuracy, acoustic
  throughput, and real transfer integrity have not been tested on physical
  devices. Send and Receive are connected to the isolated streaming decoder
  and audio `TransferLink`; software duplex-loopback tests do not simulate real
  microphone/speaker timing or prove acoustic transfer integrity.
- **Noisy stream-decoder coverage is limited:** two consecutive packets pass
  short continuous-channel tests at 15, 18, and 24 dB SNR with echo, leading
  silence, and clock drift up to +/-2,500 ppm. A prior test that applied
  independent channel distortions to each packet failed header CRC-16; that
  discontinuous setup is not representative of a continuous clock/channel.
  Longer noisy transfers and randomized conditions remain unverified.
- **Linux unverified:** this project has not been built or run on Linux. With
  the selected `record` Linux backend, capture may require the PulseAudio /
  PipeWire utilities `parecord`, `pactl`, and `ffmpeg`.
- **Android size target:** the universal release APK is 53.1 MiB, exceeding
  the SRS 50 MB package-size target. ABI-specific release APKs are 15.3–20.2 MB.
  Installed size is not measured; confirm it on-device before making an
  installed-size claim.
- **Dashboard metrics are incomplete:** live byte/packet progress, speed,
  elapsed/remaining time, mode, retries, sender response timeouts, decoder
  rejects, RS-corrected-symbol counts, a bounded timestamped event log, and a
  tone-bin SNR and FEC-corrected-bit-rate estimates are available. The SNR
  estimator is validated only against synthetic white-noise channels;
  real-device accuracy and colored noise are unverified. The BER estimate
  counts corrected bits in successfully decoded codewords and may undercount
  errors in rejected frames. Calibrated noise-floor estimates, detailed
  CRC-failure categorization, and receive-side throughput timing are not yet
  instrumented. The waveform and spectrogram visualize the captured signal;
  they are not substitutes for those metrics.
- **Later milestone work remains:** chat transport, background audio,
  notifications, and full interruption handling are not implemented yet.
