# Sound Modem Audit

Audit date: 2026-12-21
Branch: `takeover`
SRS: `SRS Sound Modem (Flutter).md`, version 1.0 (Draft)

This audit is based on a complete reading of the SRS and a fresh run of the
repository's toolchain. Existing `STATUS.md`, `DECISIONS.md`, `KNOWN_ISSUES.md`,
and report claims were treated as unverified until checked here.

## Executive result

The project has a credible pure-Dart modem/protocol core and a working
software-loopback transfer path. The current repository does **not** satisfy the
complete SRS. The primary blocker is not static analysis or unit tests: it is
the gap between software simulation and a real acoustic product. Chat,
notifications/background behavior, and several required settings and dashboard
features are absent.

The core is suitable for repair rather than a rewrite, but the project should
not be declared complete or production-ready. The immediate P1 work is to
independently stress the headless modem/protocol core beyond the existing
deterministic cases, especially randomized noise, echo, clock drift, dropped
packets, and 100 KB intact-transfer success.

## Fresh toolchain and command evidence

| Check | Result |
| --- | --- |
| `flutter --version` | Flutter 3.41.6, Dart 3.11.4 |
| `flutter doctor -v` | Android SDK 36.1.0 and Java 21 present; Android license status unknown. Windows 11 and Visual Studio Build Tools 2022 present. Linux host unavailable. |
| `flutter pub get` | Passed; dependencies resolved. |
| `dart format --set-exit-if-changed lib test tool` | Passed; 41 files, 0 changed. |
| `flutter analyze --fatal-infos` | Passed; no issues. |
| `flutter test` | Passed; all 73 tests. |
| `flutter build windows --debug` | Passed; `build\windows\x64\runner\Debug\sound_modem.exe`. |
| `flutter run -d windows --no-resident` | Passed; app launched and synchronized to the Windows device. |
| `flutter build apk --debug` | Passed; `build\app\outputs\flutter-apk\app-debug.apk`. |
| `flutter build apk --release` | Passed; universal APK size 56.1 MB. This exceeds the SRS 50 MB package target. |
| `flutter build linux --debug` | Failed exactly with `"build linux" only supported on Linux hosts.` |
| `dart run tool/snr_report.dart` | Passed. Normal mode at 15 dB: 100/100 intact packets, raw coded BER 0.001088. |
| `dart run tool/audio_transfer_report.dart` | Passed. Exact 102,400-byte payload, 100 ACKed packets, one deliberate drop/retry, final CRC-32 verified. Generated airtime 1,102.17 s, 743.3 bit/s payload goodput. |

The Android build warning was:
`SDK processing. This version only understands SDK XML versions up to 3 but an SDK XML file of version 4 was encountered.`
This did not fail the build. `flutter doctor` still reports the Android license
status as unknown.

## Repository inventory

- `lib/dsp`: MFSK modulator/demodulator, SNR estimate, spectrum.
- `lib/protocol`: CRC, frame, compression, Reed-Solomon, transfer state machine.
- `lib/audio`: platform adapter, PCM conversion, packet codec/worker, streaming
  decoder, calibration, isolated audio transfer link.
- `lib/simulation`: deterministic acoustic channel and simulated transfer link.
- `lib/screens`: home, send, receive, chat placeholder, history, settings.
- `lib/storage`: metadata-only JSONL history.
- `test`: 73 tests across protocol, DSP, audio, simulation, transfer, history,
  and widgets.
- `tool`: SNR and 100 KB audio-transfer reports.
- `docs`: protocol, manual tests, and simulated-channel report.
- Platform targets: Android, Windows, and Linux directories exist.

The repository is clean at the start of the audit and has a new `takeover`
branch. The existing Git history is retained.

## What is verified

### Headless modem/protocol core

The following were independently exercised in the fresh audit:

- CRC-16/CCITT and CRC-32/IEEE standard vectors.
- Versioned frame encoding/decoding and CRC validation.
- zlib compression selection and output-size validation.
- Interleaved Reed-Solomon RS(96,64) correction and error-budget rejection.
- MFSK loopback at 44.1 kHz and 48 kHz.
- Safe/Normal/Fast audible-band parameters.
- Preamble search at the two-second limit.
- Timing-pilot clock-drift tolerance.
- MFSK SNR estimate across modes and synthetic noise levels.
- Deterministic packet framing and MFSK at 15 dB.
- Exact 100 KiB two-way transfer through generated MFSK packets.
- One-way fallback and unconfirmed sender result.
- Cancellation and checksum-mismatch rejection.
- Adaptive mode step-down/up.

The existing test names that cover these behaviors include:
`CRC-16/CCITT-FALSE matches the standard check vector`,
`CRC-32/IEEE matches the standard check vector`,
`corrects the full 16-symbol error budget in each block`,
`Preamble locks on a signal arriving at the two-second limit`,
`MFSK estimates channel SNR across modem modes and noise levels`,
`Framing, CRC, FEC, and MFSK preserve packets at 15 dB SNR`,
`Audio transfer link verifies a full 100 KiB payload`,
`Two-way 100 KiB transfer verifies exact bytes through noisy MFSK packets`,
and `One-way audio fallback completes only as unconfirmed at the sender`.

### App/audio integration

The fresh test suite also verified:

- PCM16 conversion and calibration.
- Audio packet worker encoding/decoding for all modes.
- Incremental stream framing and consecutive frame recovery.
- Capture/playback failure handling and response timeout.
- Live Send/Receive widget integration.
- 100 KiB duplex-link loopback.
- Checksum-gated file receipt/save.
- Permission denial handling.
- Metadata-only history and checksum-gated history entries.
- Test-tone and calibration UI.
- File-size boundary handling.

The Windows app launched successfully. The Android debug and release APKs built.
No Android device, microphone, or speaker was connected.

## What remains unverified

- Real speaker/microphone transfer, latency, AGC, clipping, frequency response,
  room echo, device switching, and physical throughput.
- Android runtime permissions and foreground-service behavior.
- Linux build/run, PulseAudio/PipeWire capture, packaging, and notifications.
- Real-world 95% packet success and 99% intact-transfer acceptance.
- CPU usage under 30% on a mid-range 2019-era phone.
- Idle memory under 150 MB and installed size under 50 MB.
- Cross-platform pairwise 50 KB transfers.
- Backgrounding, phone-call interruption, and audio-device-change recovery.
- Notifications, tray/toast behavior, and do-not-disturb handling.
- Real accessibility and keyboard-navigation acceptance.

## Requirement status

Status meanings:

- **Done**: implementation was exercised by a fresh command/test in this audit.
- **Partial**: some implementation exists, but acceptance or platform
  verification is incomplete.
- **Broken**: an implemented behavior fails a stated requirement or a fresh
  build/check.
- **Missing**: no implementation was found.

### Functional requirements

| Requirement | Status | Evidence |
| --- | --- | --- |
| FR-1: text up to configurable default 4 KB | **Done** | `SendScreen` uses a 4 KiB UTF-8 formatter; `Over-limit UTF-8 input is rejected without partial corruption` passed. |
| FR-2: file picker and fixed 100 KB maximum | **Done** | `Send file picker accepts 100 KB and rejects larger files` passed; protocol validates `maxTransferBytes`. |
| FR-3: estimated transfer time before send | **Done** | `Send estimate reacts to payload and transfer mode` passed. Estimate is explicitly labeled unmeasured. |
| FR-4: compression when smaller and report it | **Done** | `uses zlib only when it reduces the payload` passed; protocol result carries `compressed`. |
| FR-5: metadata header with name, size, type, packet count, checksum, version | **Done** | `Metadata round-trips UTF-8 fields and enforces the transfer limit` passed; protocol metadata and frame version are implemented. |
| FR-6: cancel at any time | **Done** | `Cancellation sends a cancel frame and never returns success` passed. |
| FR-7: low-volume warning and test tone | **Partial** | Test tone and calibration UI exist, but no explicit low-volume warning or volume-gate was found. |
| FR-8: continuous listen and preamble auto-detection | **Done** | Receive starts persistent audio capture and the worker decodes stream framing; `Receive starts and stops live microphone capture` passed. |
| FR-9: decode metadata and show name/size before completion | **Partial** | Receiver decodes metadata and logs it, but the Receive UI does not show sender name/size before completion. |
| FR-10: final checksum and result | **Done** | `Receiver rejects incomplete and checksum-mismatched transfers` and `Receive displays and saves only checksum-verified files` passed. |
| FR-11: save/copy/discard received content | **Partial** | Verified files can be saved; received text can be displayed but no Copy action exists and no Discard action exists. |
| FR-12: configurable timeout, default 2 minutes | **Broken** | Protocol supports a timeout, but the UI uses recommended 6/8/30-second timeouts, not the SRS default 2 minutes. No configurable timeout setting exists. |
| FR-13: preamble, sync, handshake, packets, end packet | **Done** | MFSK training/sync and protocol frame tests passed; `Two-way 100 KiB transfer...` passed. |
| FR-14: sequence, length, CRC-16/CRC-32 | **Done** | Frame and transfer tests passed. |
| FR-15: Reed-Solomon or similar FEC | **Done** | Interleaved RS(96,64) correction test passed. |
| FR-16: two-way ACK/NACK default and one-way fallback | **Done** | `One-way audio fallback completes only as unconfirmed at the sender` and two-way exact-transfer tests passed. |
| FR-17: adaptive Safe/Normal/Fast mode | **Done** | `Adaptive mode backs off after errors and steps up after clean packets` passed. |
| FR-18: protocol version field and clear incompatibility message | **Partial** | Unsupported versions are rejected by protocol tests, but no dedicated UI incompatibility state/message was found. |
| FR-19: local history metadata | **Done** | `History records serialize locally and load newest first` and metadata-only UI tests passed. |
| FR-20: delete one/all history entries | **Missing** | History is read-only; no delete actions or store methods exist. |
| FR-21: received files saved only where user chooses | **Done** | `Receive displays and saves only checksum-verified files` passed with native save callback/picker. |
| FR-22: Home TEXT CHAT button opens chat screen | **Done** | `Home opens Send, Receive, and Text Chat` passed. |
| FR-23: chat message limit 500 characters | **Missing** | Chat is an informational placeholder; no input or limit exists. |
| FR-24: chat message states and ACK delivery | **Missing** | No chat transport or status state machine exists. |
| FR-25: chat session ID handshake and hangup | **Missing** | Chat placeholder only. |
| FR-26: half-duplex listen, collision backoff | **Missing** | No chat session or collision control exists. |
| FR-27: queued messages in order | **Missing** | No chat queue exists. |
| FR-28: compact chat status strip/full dashboard | **Missing** | No chat status strip or dashboard exists. |
| FR-29: chat transmit indicator/typewriter/click | **Missing** | No chat animations or sound effects exist. |
| FR-30: background chat notifications/reply | **Missing** | No notification layer exists. |
| FR-31: chat history/copy/delete | **Missing** | Chat messages are not stored or managed. |

### UI and transfer dashboard

| Requirement | Status | Evidence |
| --- | --- | --- |
| 3.1 retro theme, mono typography, touch targets, 480x640 desktop minimum | **Partial** | Four themes and responsive layouts exist; no explicit 480x640 minimum sizing or pixel-style font asset was found. |
| 3.2 Home, Send, Receive, dashboard, Result, History, Settings | **Partial** | Home/Send/Receive/History/Settings exist. Dashboard is embedded in Send/Receive; no separate Result screen. Chat is placeholder. |
| 3.3 progress, remaining/transferred, speed, time, packets, errors, noise/SNR, quality, waveform, spectrum, mode, handshake state, event log | **Partial** | Send/Receive show live progress, speed/time, packet/rejection/correction counters, SNR estimate, waveform, spectrum, mode, and event log. Receive-side throughput, calibrated noise floor, signal-quality score, detailed CRC categorization, and explicit handshake-state UI remain incomplete. |
| 3.4 animations, haptics, warning, onboarding, easter egg, reduce motion | **Partial** | Reduced-motion-aware page transitions and some UI animations exist. No haptic feedback, onboarding, easter egg, or modem sound effects were found. |
| Dashboard refresh at least 4 times/s | **Done** | Send timer uses a 250 ms period (4 Hz); receive updates are throttled to 50 ms. |
| Compact phone / multi-panel desktop dashboard | **Partial** | Responsive Send/Receive layouts exist, but not a full multi-panel desktop dashboard. |

### Notifications, settings, history, and platform services

| Requirement | Status | Evidence |
| --- | --- | --- |
| 4.5 all notification events and abstraction | **Missing** | No notification package, abstraction, Android channel, toast, D-Bus notification, or tray code exists. |
| Android foreground service, runtime notification permission, mic foreground service type | **Missing** | Android manifest contains only the app/activity; no foreground service declaration or notification permission. |
| Windows toast/actions/tray | **Missing** | No Windows toast or tray implementation exists. |
| Linux freedesktop notification/tray | **Missing** | No Linux notification/tray implementation exists. |
| Settings: theme, animation, effects, mode, frequency, save folder, notifications, language, history retention, calibration | **Partial** | Theme, audio devices, volume, test tone, and calibration exist. Default mode, frequency band, save folder, notifications, language, history retention, animation/effects settings are absent or not persisted. |
| 4.6 history date/direction/name/size/duration/speed/errors/result | **Partial** | History stores direction/name/size/mode/status/checksum/packet/resend fields, but duration, average speed, error counts, and deletion are absent. |
| 4.7 calibration test | **Done** | `Calibration starts capture, plays a tone, and stops capture` and settings widget test passed. |

### Non-functional requirements

| Requirement | Status | Evidence |
| --- | --- | --- |
| 5.1 44.1/48 kHz mono 16-bit audio | **Done** | `PlatformAudioAdapter` requests 48 kHz mono PCM16; PCM tests passed. |
| Real-time decode under 30% CPU on mid-range phone | **Missing** | No CPU measurement exists. |
| Sync within 2 seconds | **Partial** | `Preamble locks on a signal arriving at the two-second limit` passed in software. Real hardware timing is unverified. |
| 95% packet success at SNR >=15 dB Normal | **Done (software only)** | Fresh `snr_report`: 100/100 intact packets at 15 dB. |
| 99% intact 100 KB transfers under those conditions | **Partial** | Exact 100 KiB transfer passed once in software; no repeated randomized acceptance run. |
| 5.2 completed transfer always checksum-verified | **Done** | Receiver and UI tests gate display/save/history on final checksum. |
| Recover from interruptions/device changes | **Missing** | No phone-call/background/audio-device-change recovery tests or implementation were found. |
| 5.3 first-time flow under 1 minute | **Missing** | No timed usability test exists. |
| WCAG AA contrast, colour plus labels, screen reader, scalable fonts, keyboard navigation | **Partial** | Semantics and labels exist; no automated WCAG or keyboard-navigation acceptance exists. |
| 5.4 microphone only during receive/listen, clear indicator | **Partial** | Receive shows active/idle and capture lifecycle tests passed. Send also captures for ACK, as required by two-way protocol. |
| No audio recorded to disk / no data leaves device | **Done** | No audio file recording or network package/API was found; Android manifest has no INTERNET permission. |
| No encryption / privacy warning | **Done** | UI states that audio is not encrypted and may be heard nearby. |
| 5.5 shared Flutter/Dart core and thin platform adapters | **Done** | Pure-Dart core, persistent isolate worker, and `AudioAdapter` abstraction exist. |
| Unit/integration/simulated-channel tests | **Done** | 73 tests passed, including deterministic channel and audio-link tests. |
| CI builds for all platforms | **Partial** | GitHub Actions workflow exists, but it was not run in this audit. |
| 5.6 Android installed size under 50 MB | **Broken** | Fresh universal release APK was 56.1 MB. ABI-specific packaging was not rerun in this audit. |
| Idle memory under 150 MB | **Missing** | No measurement exists. |
| Battery: foreground service only during transfers | **Missing** | No foreground service implementation exists. |

### Platform-specific and acceptance requirements

| Requirement | Status | Evidence |
| --- | --- | --- |
| Android API 26+, RECORD_AUDIO, POST_NOTIFICATIONS, foreground service, no INTERNET | **Partial** | APK build passed and Android manifest has no INTERNET. `RECORD_AUDIO` is merged by plugin. POST_NOTIFICATIONS and foreground service are missing. |
| Windows 10 64-bit, WASAPI, privacy prompt/device switching | **Partial** | Windows debug build/run passed. Audio backend is SoLoud, not explicitly WASAPI; real privacy/device switching unverified. |
| Linux Ubuntu 22.04 equivalent, PulseAudio/PipeWire, sandbox access | **Missing** | Linux build cannot run on this Windows host. |
| Android/Windows/Linux only | **Done** | No iOS or macOS target directories exist. |
| Cross-platform pairwise 50 KB transfers | **Missing** | No physical pairwise test exists. |
| Background noise 55 dB / recovery | **Partial** | Deterministic white-noise and echo simulation exists; no conversation-level real-hardware test. |
| Cancelling/interruption never corrupt saved file | **Partial** | Cancellation and checksum gating passed in software; interruption recovery is missing. |
| Animations can be disabled | **Partial** | System reduce-motion is respected by page transitions; no complete animation/settings control exists. |

## Code quality and maintenance findings

1. **Large stateful screen files.** `send_screen.dart` and `receive_screen.dart`
   are approximately 1,000 lines each and combine UI, state, protocol orchestration,
   audio lifecycle, telemetry, history, and file I/O. This makes behavior hard
   to isolate and increases regression risk.
2. **No state-management layer.** The SRS suggests Riverpod/Bloc; the project
   uses local `StatefulWidget` state. This is acceptable for a prototype but
   insufficient for chat, background services, and cross-screen session state.
3. **No notification abstraction.** The required platform service layer is absent.
4. **Settings are mostly ephemeral.** Theme is in memory; default mode,
   frequency band, save folder, notification categories, history retention,
   animation level, and language are not persisted.
5. **History deletion is absent.** The store only appends and loads JSONL.
6. **Chat is a placeholder.** It does not use the protocol or audio link.
7. **The compression decoder is not streaming-bounded.** `ZLibCodec.decode`
   allocates the full output before the declared size is checked. The
   `KNOWN_ISSUES.md` already identifies this hardening gap.
8. **The core is not fully randomized/stress-tested.** Existing deterministic
   reports are useful but limited. The Normal 15 dB test uses 100 trials, while
   most other report cells use five trials. The 100 KB transfer is one trial.
9. **The MFSK implementation is computationally dense.** It uses repeated
   Goertzel scans and a persistent isolate. CPU usage is not measured.
10. **The audio adapter has no explicit device-loss recovery.** Capture and
    playback errors are surfaced, but device-change/phone-call recovery is not
    implemented.
11. **The Android manifest is minimal.** Required notification and foreground
    service declarations are absent.
12. **No real-platform run evidence.** Windows launched, but no Android device
    or Linux host was available. The app's "AUDIO LINK AVAILABLE" readiness
    text overstates hardware readiness because it is only software-integrated.

## Missing versus the SRS

The most important missing/partial areas are:

- Chat transport and all FR-23 through FR-31 behavior.
- Notification abstraction, Android foreground service, Windows toast/tray,
  and Linux freedesktop/tray.
- One-way configurable timeout/default 2 minutes.
- History deletion and complete history fields.
- Settings persistence and all missing settings categories.
- Explicit receive metadata name/size UI.
- Copy/discard received content actions.
- Low-volume warning and volume gate.
- Signal-quality score and calibrated noise floor.
- Detailed CRC failure categories and receive-side throughput.
- Interruption/device-change recovery.
- Full accessibility and keyboard acceptance.
- CPU/memory/installed-size measurement.
- Real hardware and cross-platform acceptance.

## Audit decision

The `lib/dsp`, `lib/protocol`, `lib/audio` packet worker, and simulation core
should be **kept and repaired**, not rewritten. The fresh tests and reports
show that the core's basic architecture works. The existing code is not
production-ready, however: P1 must stress it with randomized channel cases,
fix any failures, and make the core's acceptance evidence honest.

The UI and platform-service modules should be **kept but incrementally fixed**.
Chat and notifications are **missing modules**, not repair candidates. They
should be implemented only after P1 and P2 are stable.

The next step is P1: a headless, Flutter-free simulated-channel harness that
reports packet success and transfer success across Safe, Normal, and Fast modes,
with randomized SNR, echo, clock drift, volume changes, and packet loss.
