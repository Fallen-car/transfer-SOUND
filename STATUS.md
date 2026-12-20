# Sound Modem Status

Last updated: 2026-12-20

## Executive summary

The project has a Flutter app scaffold, an adaptive old-school terminal UI, and
tested pure-Dart modem and reliable-transfer cores. The deterministic acoustic
channel passed 100/100 Normal-mode packet trials at 15 dB SNR, and the frame-level
transfer simulator verified an exact 102,400-byte two-way transfer with retries.
These are software simulation results only. Send/receive/chat screens remain
honest setup previews: live audio transport is not implemented and no real
acoustic transfer has been performed.

## Plan and milestone tracking

| Milestone | Scope | Status | Exit evidence |
| --- | --- | --- | --- |
| M1 Foundations | Flutter Android/Windows/Linux scaffold, architecture, lint, CI, theme baseline, project docs | Complete | Formatter, analyzer, widget tests, Windows debug build, Android release build |
| M2 Core modem | Pure-Dart protocol/DSP, CRC, framing, FEC, modulation, noisy-channel simulation | Complete | Formatter/analyzer, 26 tests, reproducible SNR/BER report |
| M3 Reliable transfer | Handshake, metadata, ACK/NACK, retries, modes, cancellation, checksum verification | Complete | 35 tests; exact-byte 102,400-byte transfer and one-way loss recovery |
| M4 Audio I/O | Capture/playback adapters, permissions, device and calibration flows | In progress | Platform builds and documented real-device test limitations |
| M5 UI | Send/receive/dashboard/result/history/settings, accessible retro UI and visualizations | Not started (M1 shell only) | Widget tests, responsive checks, all dashboard fields represented |
| M6 Chat | Half-duplex session, queue, message states, history | Not started | State-machine and widget tests |
| M7 Notifications/background | Platform notifications, Android foreground audio service, desktop tray | Not started | Package/platform verification and platform-specific checks |
| M8 Hardening | Interruptions, privacy, accessibility, performance/resource checks | Not started | Automated checks plus explicit manual gaps |
| M9 Packaging/docs | Builds, protocol/user/developer docs, reports, hand test instructions | Not started | Release builds where supported and honest final report |

## Environment and test limits

- Flutter 3.41.6 and Dart 3.11.4 are installed.
- Windows desktop build tools and Windows 11 are available.
- Android SDK 36.1.0 is present. `flutter build apk` succeeded for debug and
  release, though `flutter doctor` still reports Android license status unknown.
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
- Added responsive home, send setup, receive setup, chat information, history
  empty state, and theme settings.
- Implemented accessible send-mode estimates based on SRS target rates and a
  UTF-8 byte limit. The UI explicitly labels estimates as unmeasured and blocks
  sending until the audio transport exists.
- Added phosphor, amber, blue, and paper themes; desktop navigation rail and
  compact-width navigation bar; reduced-motion-aware page transitions.
- Added CI workflow and local `tool/ci.ps1` verification script.
- Removed the Flutter template's debug/profile INTERNET permissions. The merged
  Android debug manifest contains no INTERNET permission.
- Ran the Windows app and visually inspected the home and send screens at
  1280 x 720. Compact layouts were checked in widget tests; no Android screen
  capture is possible without a connected device/emulator.

### In progress

- M1 is complete and tagged `m1`.
- M2 is complete, passed the project quality gates, and is tagged `m2`.
- M3 is complete and passed the project quality gates; tag `m3` is pending.
- M4 is active: evaluate a shared low-latency audio path and platform adapters.
- M5 UI has only its initial shell and setup previews; the transfer dashboard,
  history persistence, files, and functional send/receive remain unfinished.

### Next

- Verify plugin/platform support before choosing the M4 audio I/O implementation.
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
| `flutter build windows --debug` | Pass |
| `flutter build apk --debug` | Pass |
| `flutter build apk --release` | Pass; APK 44.7 MB (installed size not measured) |
| Merged Android manifest INTERNET permission | None found |
| `flutter build linux --debug` | Not supported on this Windows host; command confirms Linux hosts are required |
| GitHub Actions workflow | Added but not run remotely |
| `dart run tool\snr_report.dart` | Pass; output persisted in `docs/SIMULATED_CHANNEL_REPORT.md` |
| Simulated Normal mode at 15 dB | 100/100 intact packets; 0.001088 raw coded BER; 115.8 bit/s payload goodput |
| Simulated two-way transfer | Exact 102,400-byte payload reconstructed after two dropped data-frame attempts; final CRC-32 verified |
| Simulated one-way fallback | Repeated frames recovered after one dropped data frame; receiver completed; sender correctly reported unconfirmed |
| Real acoustic transfer / throughput / BER | Not measured; no audio I/O or physical test hardware |

## M2 results and limits

- Implemented CRC-16/CCITT, CRC-32/IEEE, versioned framing, zlib compression
  when it reduces size, and Reed-Solomon RS(255,223) coding.
- Implemented audible 4-FSK with preamble/sync search, periodic timing pilots,
  a guard interval, and a deterministic channel simulator for noise, echo,
  volume changes, clock drift, leading silence, and packet drops.
- The simulated 32-byte packet goodput was 11.6 bit/s (Safe), 115.8 bit/s
  (Normal), and 231.7 bit/s (Fast). Nominal raw rates were 100, 1,000, and
  2,000 bit/s respectively. These are software results, not hardware results.
- The 100-trial Normal/15 dB run passed the SRS's packet-success threshold.
  Other mode/SNR report cells used only five deterministic trials.
- The 100 KiB reliability test uses an in-memory frame link with simulated frame
  loss; it does not pass the entire transfer through generated acoustic samples.
- Physical audio I/O, real-world 100 KiB throughput, and hardware packet-error
  rates remain unmeasured.
