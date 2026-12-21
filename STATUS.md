# Sound Modem Status

Last updated: 2026-12-21

## Takeover audit milestone (2026-12-21)

### Done

- Read the complete SRS and audited the repository, Git history, status files,
  reports, tests, and source.
- Created the `takeover` branch and retained the existing Git history.
- Ran a fresh `flutter pub get`, `flutter analyze --fatal-infos`,
  `flutter test`, formatting check, Windows debug build/run, Android debug and
  release builds, and Linux build attempt.
- Ran the SNR report and exact 100 KiB audio-transfer report.
- Wrote `AUDIT.md` with command evidence and an SRS requirement-by-requirement
  status table.
- Chose to repair the existing pure-Dart core rather than rewrite it.

### Audit results

- `flutter analyze --fatal-infos`: pass, no issues.
- `flutter test`: pass, all 73 tests.
- Windows debug build/run: pass.
- Android debug APK: pass.
- Android universal release APK: pass at 56.1 MB, over the SRS 50 MB target.
- Linux build: cannot run on this Windows host.
- Normal 15 dB simulation: 100/100 intact packets.
- Exact 100 KiB software audio transfer: verified, one deliberate retry.
- No real microphone/speaker, Android device, or Linux host was available.

### In progress

- P1: build a randomized headless modem/protocol stress harness and use it to
  find concrete failures before changing the core.

### Next

- Add seeded randomized channel scenarios and report packet/transfer success
  versus SNR for Safe, Normal, and Fast.
- Fix only failures demonstrated by the harness.
- Tag the audit milestone and begin P1.

### Blockers

- Real acoustic hardware and Linux build/run remain unavailable.
- The Android license status is unknown, although debug/release APK builds
  succeeded.

## P1 core milestone (2026-12-21)

### Done

- Added `tool/p1_stress_report.dart`, a Flutter-free seeded randomized packet
  harness with 48 kHz mono PCM16 WAV round-trip, SNR, volume, echo, clock
  drift, and leading silence.
- Ran 20 trials per Safe/Normal/Fast scenario at 0, 5, 10, 15, and 20 dB.
- Found and fixed negative clock-drift truncation in `MfsKModem`.
- Added a focused negative-drift test.
- Re-ran the P1 harness: Normal/15 dB passed 20/20 intact packets; all three
  modes met 95% or better in every SNR scenario in the seeded run.

### Test results

- `dart run tool/p1_stress_report.dart`: pass; randomized report persisted in
  `docs/SIMULATED_CHANNEL_REPORT.md`.
- `flutter test test\dsp_test.dart --plain-name "Timing pilots tolerate
  substantial negative clock drift"`: pass.
- `dart format --set-exit-if-changed lib test tool`: pass; 42 files, 0 changed.
- `flutter analyze --fatal-infos`: pass; no issues.
- `flutter test`: pass; all 74 tests.
- `flutter build windows --debug`: pass.
- `flutter build apk --debug`: pass.
- P1 is ready to commit and tag.

### Next

- Run full `flutter analyze`, `flutter test`, formatting, and build gates.
- Commit and tag P1.
- Start P2 by strengthening 100 KB transfer stress, one-way fallback, and
  dropped-packet/ACK recovery evidence.

## P2 reliable-transfer milestone (2026-12-21)

### Done

- Added `tool/p2_transfer_report.dart`, a Flutter-free seeded 100 KiB
  two-way transfer harness.
- Deliberately dropped three data-frame attempts and one ACK response in each
  of five trials.
- Verified exact payload bytes and final CRC-32 in every trial.
- Confirmed zero decoder failures and 20 successful retries.

### Test results

- `dart run tool/p2_transfer_report.dart`: pass; 5/5 completed, 5/5
  CRC-32 verified, 20 resends, 20 deliberate drops, zero decode failures.
- `flutter test`: pass; all 74 tests, including exact 100 KiB two-way audio
  transfer, one-way fallback, cancellation, checksum mismatch, and adaptive
  mode tests.
- `flutter analyze --fatal-infos`: pass; no issues.
- `dart format --set-exit-if-changed lib test tool`: pass.
- P2 is ready to commit and tag.

### Next

- Start P3 with real audio I/O lifecycle and loopback verification.
- Keep hardware claims explicit: no physical microphone/speaker test exists.

## P3 audio-I/O milestone (2026-12-21)

### Done

- Verified the existing `AudioAdapter` abstraction, `PlatformAudioAdapter`,
  PCM conversion, calibration lifecycle, capture/playback failure handling,
  test tone, device selection, and isolated `AudioTransferLink`.
- Added an explicit same-device speaker-to-microphone loopback checklist to
  `docs/MANUAL_TESTS.md`.
- Confirmed the automated calibration test uses a fake adapter and does not
  prove real hardware behavior.

### Blockers

- No physical microphone/speaker, Android device, or Linux host was available.
- Real device loopback, latency, clipping, AGC, privacy prompts, and
  audio-server behavior remain unverified.

### Next

- P4: finish the live dashboard/result UX and explicit missing metrics.

## Executive summary

The project has a Flutter app scaffold, an adaptive old-school terminal UI, and
tested pure-Dart modem and reliable-transfer cores. The deterministic acoustic
channel passed 100/100 Normal-mode packet trials at 15 dB SNR, and the frame-level
transfer simulator verified an exact 102,400-byte two-way transfer with retries.
A second end-to-end simulation passed that payload through generated MFSK audio
packets at 18 dB, including one retry and final CRC-32 verification. These are
software simulation results only. Send and Receive now use the isolated audio
transfer link, show actual transfer progress, gate success on checksum
verification, and save received files through the native picker. A widget test
verified a file receipt through generated audio packets. No physical acoustic
transfer has been performed.

## Plan and milestone tracking

| Milestone | Scope | Status | Exit evidence |
| --- | --- | --- | --- |
| M1 Foundations | Flutter Android/Windows/Linux scaffold, architecture, lint, CI, theme baseline, project docs | Complete | Formatter, analyzer, widget tests, Windows debug build, Android release build |
| M2 Core modem | Pure-Dart protocol/DSP, CRC, framing, FEC, modulation, noisy-channel simulation | Complete | Formatter/analyzer, 26 tests, reproducible SNR/BER report |
| M3 Reliable transfer | Handshake, metadata, ACK/NACK, retries, modes, cancellation, checksum verification | Complete | 35 tests; exact-byte 102,400-byte transfer and one-way loss recovery |
| M4 Audio I/O | Capture/playback adapters, permissions, device and calibration flows | Complete (hardware validation pending) | Windows debug and Android debug/release builds; merged Android permissions; PCM/calibration tests |
| M5 UI | Send/receive/dashboard/result/history/settings, accessible retro UI and visualizations | In progress | Live Send/Receive link, checksum-gated result, metadata history, and received-file saving pass software-loopback tests; full SRS dashboard metrics remain |
| M6 Chat | Half-duplex session, queue, message states, history | Not started | State-machine and widget tests |
| M7 Notifications/background | Platform notifications, Android foreground audio service, desktop tray | Not started | Package/platform verification and platform-specific checks |
| M8 Hardening | Interruptions, privacy, accessibility, performance/resource checks | Not started | Automated checks plus explicit manual gaps |
| M9 Packaging/docs | Builds, protocol/user/developer docs, reports, hand test instructions | Not started | Release builds where supported and honest final report |

## Environment and test limits

- Flutter 3.41.6 and Dart 3.11.4 are installed.
- Windows desktop build tools and Windows 11 are available.
- Android SDK 36.1.0 is present. Debug, release, and ABI-split release APKs
  built successfully; `flutter doctor` still reports Android license status
  unknown.
- No Android device/emulator is currently connected.
- Linux is not available as a build host in this Windows environment.
- No live acoustic transfer or physical microphone/speaker test has been done.
- Android and Linux build results do not prove that the app runs correctly on
  each target device or desktop distribution.

## Current milestone

### Done

- Read the full SRS and created the autonomous milestone plan and decision log.
- Initialized Git on the requested `dev` branch.
- Created Android (API 26+), Windows, and Linux Flutter targets.
- Added responsive home, send setup, receive setup, chat information, local
history, and theme settings.
- Implemented accessible send-mode estimates based on SRS target rates and a
  UTF-8 byte limit. The UI explicitly labels estimates as unmeasured; live
  transfer status is shown separately from those estimates.
- Added phosphor, amber, blue, and paper themes; desktop navigation rail and
  compact-width navigation bar; reduced-motion-aware page transitions.
- Added a metadata-only local JSONL history store and a History screen with
  loading, empty, loaded, and retryable error states. Completed entries require
  checksum verification; message and file contents are not stored. Live Send
  and Receive flows now create entries only for checksum-verified transfers.
- Added CI workflow and local `tool/ci.ps1` verification script.
- Removed the Flutter template's debug/profile INTERNET permissions. The merged
  Android debug manifest contains no INTERNET permission.
- Ran the Windows app and visually inspected the home, settings, and receive
  screens and the new History empty state at 1264 x 712. Compact layouts were
  checked in widget tests; no Android screen capture is possible without a
  connected device/emulator.

### In progress

- M1 is complete and tagged `m1`.
- M2 is complete, passed the project quality gates, and is tagged `m2`.
- M3 is complete, passed the project quality gates, and is tagged `m3`.
- M4 is complete and tagged `m4`: shared PCM capture/playback adapter, device
  selection APIs, test tone, volume control, calibration analysis, and Android
  microphone permission are implemented. Windows debug and Android debug,
  release, and ABI-split release builds pass. Real hardware and Linux operation
  remain unverified.
- M5 is active: Settings exposes speaker selection, volume, test tone,
  microphone device refresh, and calibration. Receive starts/stops the
  microphone, displays a live waveform and level, decodes protocol packets in
  the worker isolate, reports transfer progress, displays text only after
  checksum verification, and saves verified files through the native picker.
  Send transmits 4 KiB text or files up to 100 KiB with progress, cancellation,
  live speed/time/packet reporting, timeout counts, RS-corrected-symbol counts,
  and checksum-gated result/history. The metadata-only History store is
  connected to both flows. Receive paints a live waveform and spectrogram using
  frequency-band levels computed in the DSP isolate, and reports decoder
  rejects, corrected symbols, tone-bin SNR estimates, and an FEC-corrected-bit
  rate estimate. Both transfer dashboards include a bounded, timestamped
  event log for handshakes, packet progress, retries, correction/rejection
  events, and final outcomes. The BER estimate may undercount errors in
  rejected frames. Calibrated noise-floor estimates, detailed CRC-failure
  categorization, and real-device validation remain outstanding. The SNR
  estimate is tested in simulation only. The Windows file chooser was opened
  and cancelled without selecting a user file; Receive was visually checked at
  1264 x 712 with capture idle.
- Added a pure-Dart audio packet envelope: Safe-mode length/mode header, CRC-16,
  RS-protected MFSK body, and explicit silent guards. It passes synthetic
  leading-silence/noise/echo/clock-drift tests. Incremental sample-stream
  framing now locates consecutive packets, and a persistent Dart isolate handles
  packet encoding and decoding away from the UI isolate.
- Added an audio `TransferLink` over the platform audio interface. Two fake
  duplex audio adapters completed an exact 102,400-byte, 100-packet,
  checksum-verified transfer in software; playback and capture failures are
  surfaced and microphone capture is released. Send and Receive now use this
  link; a widget test decoded a complete file transfer and exercised the save
  callback. This does not model real playback/microphone timing or channel
  noise.
- The streaming decoder also recovered two consecutive frames in a continuous
  simulated channel at 15, 18, and 24 dB SNR, with echo and clock drift up to
  +/-2,500 ppm. This is short-packet simulation coverage, not a 100 KiB noisy
  acoustic-link result.
- Connected the envelope to a simulation-only `TransferLink`. An exact
  102,400-byte two-way transfer passed at 18 dB SNR with 100 acknowledged data
  packets, one deliberate drop/retry, and final CRC-32 verification. Summed
  generated waveform airtime was 1,102.17 s (743.3 bit/s payload goodput);
  this does not model real playback or microphone latency.

### Next

- Finish M5 by implementing or explicitly documenting the remaining dashboard
  telemetry gaps (including calibrated noise floor, detailed CRC/error
  categorization, and receive-side throughput), then review the UI at shipped
  sizes.
- Continue with chat transport, notifications/background services, and
  interruption/privacy hardening in M6–M8.
- Keep transfer success gated on final checksum verification; do not present
  protocol simulation as a real acoustic transfer.

### Blockers

- No Linux build host, Android device, or acoustic hardware session is available.
- Linux packaging and real speaker/microphone performance remain unverified.

## Test results

| Check | Result |
| --- | --- |
| `dart format --set-exit-if-changed lib test tool` | Pass |
| `flutter analyze --fatal-infos` | Pass; no issues |
| `flutter test` | Pass; all 35 tests (widget, protocol, DSP, simulation, transfer) |
| `flutter test` (after M4) | Pass; all 41 tests |
| `flutter test` (after M5 UI work) | Pass; all 51 tests, including microphone denial, capture start/stop, test tone, calibration UI, file-size boundary, audio packet framing, and two-way/one-way acoustic simulation |
| `flutter test` (after local history UI/store) | Pass; all 57 tests, including JSONL ordering/corruption, checksum gating, text-metadata privacy, loaded/empty/error/retry history states |
| `flutter test` (after isolated audio transfer link) | Pass; all 68 tests, including all three worker modulation modes, noisy consecutive-frame decoding, exact 100 KiB duplex-link loopback, capture/playback failure handling, and response timeout |
| `flutter analyze --fatal-infos` | Pass after isolated audio transfer changes; no issues |
| `dart format --set-exit-if-changed lib test tool` | Pass after isolated audio transfer changes |
| `flutter build windows --debug` | Pass after isolated audio transfer changes |
| `flutter build apk --debug` | Pass after isolated audio transfer changes |
| `flutter test test\\audio_packet_test.dart` | Pass; four envelope tests, including noisy simulated-channel recovery and a multi-codeword transfer chunk |
| `dart run tool\\audio_transfer_report.dart` | Pass; exact 102,400-byte two-way audio-packet simulation; 1,102.17 s generated airtime, 743.3 bit/s payload goodput |
| `flutter build windows --debug` (after M4) | Pass |
| `flutter build apk --debug` (after M4) | Pass |
| `flutter build apk --release` | Pass; universal APK 53.1 MiB (installed size not measured; exceeds the SRS 50 MB package-size target) |
| `flutter build apk --release --split-per-abi` | Pass; armeabi-v7a 15.3 MB, arm64-v8a 18.5 MB, x86_64 20.2 MB |
| `flutter build windows --debug` (after M5 audio UI) | Pass |
| `flutter build apk --debug` (after M5 audio UI) | Pass |
| `flutter build windows --debug` (after file-picker changes) | Pass |
| `flutter build apk --debug` (after file-picker changes) | Pass |
| `flutter build windows --debug` (after audio packet simulation) | Pass |
| `flutter build apk --debug` (after audio packet simulation) | Pass |
| `flutter build windows --debug` (after local history UI/store) | Pass |
| `flutter build apk --debug` (after local history UI/store) | Pass |
| `flutter test` (after live Send/Receive integration) | Pass; all 70 tests, including checksum-verified file reception/save, corrupt-checksum rejection, permission denial, 100 KiB duplex audio-link transfer, and concurrent capture cleanup |
| `flutter analyze --fatal-infos` | Pass after live Send/Receive integration; no issues |
| `dart format --set-exit-if-changed lib test tool` | Pass after live Send/Receive integration |
| `flutter build windows --debug` (after live Send/Receive integration) | Pass |
| `flutter build apk --debug` (after live Send/Receive integration) | Pass |
| Windows UI visual check | Pass at 1264 × 712; Receive empty/listening state inspected; microphone was not activated |
| `flutter test` (after spectrogram integration) | Pass; all 72 tests |
| `flutter analyze --fatal-infos` (after spectrogram integration) | Pass; no issues |
| `dart format --set-exit-if-changed lib test tool` (after spectrogram integration) | Pass |
| `flutter build windows --debug` (after spectrogram integration) | Pass |
| `flutter build apk --debug` (after spectrogram integration) | Pass |
| `flutter test test\\audio_spectrum_test.dart` | Pass; known-tone dBFS estimate, silence floor, unsupported sample-rate rejection |
| Windows Receive UI visual check (after spectrogram integration) | Pass at 1264 × 712; blank spectrogram placeholder renders at idle; microphone was not activated |
| `flutter test` (after timeout and RS correction telemetry) | Pass; all 72 tests, including exact 100 KiB audio-link transfer, one-way timeout reporting, and verified file receipt |
| `flutter analyze --fatal-infos` (after timeout and RS correction telemetry) | Pass; no issues |
| `dart format --set-exit-if-changed lib test` and `git diff --check` | Pass |
| `flutter build windows --debug` (after timeout and RS correction telemetry) | Pass |
| `flutter build apk --debug` (after timeout and RS correction telemetry) | Pass |
| `flutter test test\\widget_test.dart` (after dashboard event log) | Pass; all 13 widget tests, including timestamped packet/verification and failure events |
| `flutter test` (after dashboard event log) | Pass; all 72 tests |
| `flutter analyze --fatal-infos` (after dashboard event log) | Pass; no issues |
| `dart format --set-exit-if-changed lib test` and `git diff --check` | Pass |
| `flutter build windows --debug` (after dashboard event log) | Pass |
| `flutter build apk --debug` (after dashboard event log) | Pass |
| `flutter test test\\dsp_test.dart --plain-name 'MFSK estimates channel SNR across modem modes and noise levels'` | Pass; all three modes within 6 dB for synthetic 5, 15, and 24 dB AWGN |
| `flutter test` (after SNR instrumentation) | Pass; all 73 tests |
| `flutter analyze --fatal-infos` (after SNR instrumentation) | Pass; no issues |
| `dart format --set-exit-if-changed lib test` | Pass |
| `git diff --check` | Pass |
| `flutter build windows --debug` (after SNR instrumentation) | Pass |
| `flutter build apk --debug` (after SNR instrumentation) | Pass |
| `flutter test` (after FEC-corrected BER telemetry) | Pass; all 73 tests |
| `flutter analyze --fatal-infos` (after FEC-corrected BER telemetry) | Pass; no issues |
| `flutter test test\\widget_test.dart --plain-name 'Receive starts and stops live microphone capture'` | Pass |
| `flutter test test\\widget_test.dart --plain-name 'Receive displays and saves only checksum-verified files'` | Pass; generated MFSK packet loopback, file content exact, sanitized name, checksum-gated history |
| `flutter test test\\widget_test.dart --plain-name 'Receive reports denied microphone permission without listening'` | Pass |
| Merged Android manifest `RECORD_AUDIO` | Present |
| Merged Android manifest `INTERNET` | None found |
| `flutter build linux --debug` | Not supported on this Windows host; command confirms Linux hosts are required |
| GitHub Actions workflow | Added but not run remotely |
| `dart run tool\snr_report.dart` | Pass; output persisted in `docs/SIMULATED_CHANNEL_REPORT.md` |
| Simulated Normal mode at 15 dB | 100/100 intact packets; 0.001088 raw coded BER; 115.8 bit/s payload goodput |
| Simulated two-way transfer | Exact 102,400-byte payload reconstructed after two dropped data-frame attempts; final CRC-32 verified |
| Simulated one-way fallback | Repeated frames recovered after one dropped data frame; receiver completed; sender correctly reported unconfirmed |
| Simulated two-way audio-packet transfer | Exact 102,400-byte payload; 100 packets acknowledged, one deliberate drop/retry, 0 decoder failures, final CRC-32 verified at 18 dB |
| Real acoustic transfer / throughput / BER | Not measured; no physical audio hardware or Android device available |

## M2 results and limits

- Implemented CRC-16/CCITT, CRC-32/IEEE, versioned framing, zlib compression
  when it reduces size, and interleaved Reed-Solomon RS(96,64) coding.
- Implemented audible 4-FSK for Safe/Normal and 8-FSK for Fast, with
  preamble/sync search, periodic timing pilots, three repeated Safe-mode
  header copies, a guard interval, and a deterministic channel simulator for
  noise, echo, volume changes, clock drift, leading silence, and packet drops.
- The historical simulated 32-byte packet report measured 11.6 bit/s (Safe),
  115.8 bit/s (Normal), and 231.7 bit/s (Fast) with nominal raw rates of 100,
  1,000, and 2,000 bit/s. That report used the earlier 4-FSK/FEC design;
  current Fast uses 8-FSK at 3,000 nominal raw bit/s and has not yet been
  rerun through the report harness.
- The 100-trial Normal/15 dB run passed the SRS's packet-success threshold.
  Other mode/SNR report cells used only five deterministic trials.
- The two-way 100 KiB transfer also passed through a simulation-only audio link
  that modulates and demodulates every protocol frame. Its 743.3 bit/s payload
  goodput is based on generated sample airtime, not real-time playback.
- Physical audio I/O, real-world 100 KiB throughput, and hardware packet-error
  rates remain unmeasured.

## M4 audio I/O results and limits

- Added a platform adapter for mono 48 kHz PCM16 microphone capture and
  speaker playback, device enumeration/selection, volume, and a bounded test
  tone. PCM conversion and synthetic calibration analysis have unit tests.
- Windows debug and Android debug/release builds pass. The merged Android
  manifest has `RECORD_AUDIO` and does not request `INTERNET`.
- The universal release APK is 53.1 MiB. ABI-specific release APKs are
  15.3–20.2 MB; installed size has not been measured. Ship ABI-specific
  packages if the 50 MB distribution limit is strict.
- No physical microphone, speaker, Android device, or Linux host was available,
  so device switching, permissions at runtime, calibration accuracy, and audio
  latency still need manual verification. Linux capture also depends on the
  PulseAudio/PipeWire utilities documented in `DECISIONS.md`.
