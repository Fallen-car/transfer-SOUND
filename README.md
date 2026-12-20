# Sound Modem

Flutter app for transferring short text and files between nearby devices using
sound. The supplied [SRS](./SRS%20Sound%20Modem%20%28Flutter%29.md) is the
product specification. The app is designed to work offline; it does not use a
GPT service or send data to a network.

## Current status

The project scaffold and initial responsive UI are in progress. The send,
receive, and chat screens currently explain that the acoustic transport is not
connected; no transfer is performed yet. See [STATUS.md](./STATUS.md) for
milestone progress and verified results.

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
