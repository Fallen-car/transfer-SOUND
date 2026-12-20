# Sound Modem

Flutter app for transferring short text and files between nearby devices using
sound. The supplied [SRS](./SRS%20Sound%20Modem%20%28Flutter%29.md) is the
product specification. The app is designed to work offline; it does not use a
GPT service or send data to a network.

## Current status

The Flutter foundation, audible-band MFSK/protocol core, reliable-transfer
state machine, deterministic simulation, and cross-platform audio I/O adapter
are implemented and tested. Settings can test/calibrate audio and Receive can
show live microphone levels, but the demodulator is not connected, so the app
does not yet transfer data. Send can prepare text and select files up to the
100 KiB limit, but does not transmit them. See [STATUS.md](./STATUS.md)
for milestone progress and verified results, [PROTOCOL.md](./docs/PROTOCOL.md)
for the current wire format, and
[SIMULATED_CHANNEL_REPORT.md](./docs/SIMULATED_CHANNEL_REPORT.md) for simulation
measurements and limitations. Physical-device instructions and uncompleted
checks are tracked in [MANUAL_TESTS.md](./docs/MANUAL_TESTS.md) and
[KNOWN_ISSUES.md](./KNOWN_ISSUES.md).

History is stored locally as transfer metadata only, and completed entries
require final checksum verification. The screen and store are ready, but
entries are not yet produced by normal app flows because live transfer
integration is still in progress.

## Requirements

- Flutter 3.41.6 or newer with Dart 3.11.4 or newer.
- Android SDK/Java for Android builds, Visual Studio Build Tools for Windows,
  or GTK development libraries for Linux.

## Run and verify

```powershell
flutter pub get
flutter run -d windows
flutter analyze
flutter test
```

For static checks, run `.\tool\ci.ps1`. The platform scaffold targets Android
(API 26+), Windows, and Linux. It does not include iOS or macOS.
