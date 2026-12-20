# Sound Modem Status

Last updated: 2026-12-20

## Executive summary

The project now has a Flutter app scaffold, an adaptive old-school terminal UI,
and green foundation checks. Send/receive/chat screens are honest setup previews:
the audio transport is not implemented and no transfer is performed. No acoustic
success, throughput, or error-rate results exist yet.

## Plan and milestone tracking

| Milestone | Scope | Status | Exit evidence |
| --- | --- | --- | --- |
| M1 Foundations | Flutter Android/Windows/Linux scaffold, architecture, lint, CI, theme baseline, project docs | Complete | Formatter, analyzer, widget tests, Windows debug build, Android release build |
| M2 Core modem | Pure-Dart protocol/DSP, CRC, framing, FEC, modulation, noisy-channel simulation | Not started | Focused unit/integration tests and reproducible SNR/BER report |
| M3 Reliable transfer | Handshake, metadata, ACK/NACK, retries, modes, cancellation, checksum verification | Not started | Exact-byte simulated transfers, including 100 KB |
| M4 Audio I/O | Capture/playback adapters, permissions, device and calibration flows | Not started | Platform builds and documented real-device test limitations |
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

- M1 is complete. M2 core protocol/DSP is the next implementation milestone.
- M5 UI has only its initial shell and setup previews; the transfer dashboard,
  history persistence, files, and functional send/receive remain unfinished.

### Next

- Implement the headless protocol core with unit tests, then a reproducible
  simulated acoustic channel and measured BER/success-rate report.
- Keep transfer success gated on final checksum verification.

### Blockers

- No Linux build host, Android device, or acoustic hardware session is available.
- Linux packaging and real speaker/microphone performance remain unverified.

## Test results

| Check | Result |
| --- | --- |
| `dart format --set-exit-if-changed lib test` | Pass |
| `flutter analyze --fatal-infos` | Pass; no issues |
| `flutter test` | Pass; 5 widget tests |
| `flutter build windows --debug` | Pass |
| `flutter build apk --debug` | Pass |
| `flutter build apk --release` | Pass; APK 44.7 MB (installed size not measured) |
| Merged Android manifest INTERNET permission | None found |
| `flutter build linux --debug` | Not supported on this Windows host; command confirms Linux hosts are required |
| GitHub Actions workflow | Added but not run remotely |
| Acoustic transfer / throughput / BER | Not measured |
