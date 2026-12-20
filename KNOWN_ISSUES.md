# Known Issues and Verification Gaps

- **No hardware verification:** microphone capture, speaker playback, runtime
  permission prompts, device switching, calibration accuracy, acoustic
  throughput, and real transfer integrity have not been tested on physical
  devices. Receive can monitor raw microphone levels, and the packet envelope
  passes generated-sample tests, but streaming demodulation and a live audio
  `TransferLink` are not connected to it or to Send.
- **Linux unverified:** this project has not been built or run on Linux. With
  the selected `record` Linux backend, capture may require the PulseAudio /
  PipeWire utilities `parecord`, `pactl`, and `ffmpeg`.
- **Android size target:** the universal release APK is 53.1 MiB, exceeding
  the SRS 50 MB package-size target. ABI-specific release APKs are 15.3–20.2 MB.
  Installed size is not measured; confirm it on-device before making an
  installed-size claim.
- **History awaits live transfer integration:** a metadata-only local JSONL
  store and History screen are implemented, but no production transfer flow can
  create an entry until checksum-verified results are connected to the store.
- **Later milestone work remains:** received-file saving, an end-to-end live
  transfer dashboard, chat transport, background audio, notifications, and
  full interruption handling are not implemented yet.
