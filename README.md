# Sound Modem

Flutter app for transferring short text and files between nearby devices using
sound. The supplied [SRS](./SRS%20Sound%20Modem%20%28Flutter%29.md) is the
product specification. The app is designed to work offline; it does not use a
GPT service or send data to a network.

## Current status

The Flutter foundation, audible-band MFSK/protocol core, reliable-transfer
state machine, deterministic simulation, and cross-platform audio I/O adapter
are implemented and tested. Send and Receive now use the isolated audio
transfer link; checksum-verified text can be displayed, files can be saved,
and completed transfers are recorded as metadata-only local history. This
software path passes loopback tests, but no physical speaker/microphone
transfer has been validated. See [STATUS.md](./STATUS.md)
for milestone progress and verified results, [PROTOCOL.md](./docs/PROTOCOL.md)
for the current wire format, and
[SIMULATED_CHANNEL_REPORT.md](./docs/SIMULATED_CHANNEL_REPORT.md) for simulation
measurements and limitations. Physical-device instructions and uncompleted
checks are tracked in [MANUAL_TESTS.md](./docs/MANUAL_TESTS.md) and
[KNOWN_ISSUES.md](./KNOWN_ISSUES.md).

History is stored locally as transfer metadata only, and completed entries
require final checksum verification. Message contents and file bytes are not
stored in history. The app remains offline and does not send content to GPT or
any network service.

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
