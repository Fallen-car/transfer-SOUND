# Manual Device Test Checklist

These checks require physical hardware. None have been completed in this
environment. Automated tests exercise the live Send/Receive integration using
software audio loopback, but do not validate device latency, acoustics, or
real-world throughput.

## Same-device audio loopback (required before hardware claims)

Use the same device's speaker and microphone. This verifies the real platform
audio adapter, PCM capture/playback path, device selection, and calibration
pipeline without requiring a second device.

1. Open **Settings** and select the intended speaker and microphone.
2. Set the output volume to a safe level, play the test tone, and confirm the
   speaker produces a 1 kHz tone.
3. Start **Calibrate** while the speaker is near the microphone. Record the
   displayed tone dBFS and RMS dBFS.
4. Mute or move the speaker away and repeat. The tone level should fall
   substantially while the RMS floor remains plausible.
5. Open **Receive**, start listening, and place the speaker near the microphone.
   Play the test tone again. Confirm the waveform, input meter, spectrogram, and
   live level respond, then stop listening and confirm capture stops.
6. Repeat at 44.1 kHz and 48 kHz if the device exposes both rates. Record device
   names, OS version, selected audio server, latency, clipping, and any
   permission/device-switch errors.

Do not claim the real audio path works until this checklist is completed on a
physical device. The automated calibration test only verifies the lifecycle
with a fake adapter.

## Windows 10/11

1. Build and launch with `flutter run -d windows`.
2. Open **Settings** and play the test tone. Confirm it comes from the selected
   speaker and that changing the volume slider changes its loudness.
3. Use **Allow & Refresh Microphones**. Confirm the OS microphone privacy
   controls permit access and that available input devices appear.
4. Put the speaker near the microphone, select the intended devices, and run
   **Calibrate**. Confirm a dBFS result appears. Repeat with the speaker muted;
   the measured tone level should fall substantially.
5. Open **Receive**, choose **Start Listening**, and verify the OS microphone
   indicator appears, the waveform, input meter, and spectrogram respond to
   sound, and **Stop Listening** removes the active indicator.
6. Attempt to leave Receive while listening. Confirm capture stops before the
   screen closes.
7. With a second supported device, run the two-device acoustic acceptance steps
   below. Confirm success appears only after checksum verification.
8. In **Send**, confirm the native picker accepts a 100 KiB file and rejects
   any file larger than 102,400 bytes. Confirm text is limited to 4 KiB and the
   estimate is labeled as a target-rate estimate, not measured throughput.
9. During a transfer, confirm the event log timestamps handshake, packet,
   retry/correction, and final verification or failure events.

## Android 8.0+

1. Install the release APK matching the device ABI from
   `build/app/outputs/flutter-apk/` (or install a debug APK).
2. Verify the app does not request network access. Open **Settings** and play
   the test tone.
3. Start **Calibrate** and grant microphone access only when Android prompts.
   Confirm calibration displays a dBFS result; deny permission once and verify
   the app explains that access is needed without showing a successful result.
4. Start and stop **Receive**. Confirm the Android privacy indicator is active
   only while listening and that the live input level changes in response to
   sound.
5. Repeat with wired/Bluetooth audio devices if available, then disconnect
   them while idle and while listening. Record any capture/playback errors.
6. With a second supported device, run the two-device acoustic acceptance steps
   below. Confirm received files save to a user-selected location and transfer
   history contains metadata only.
7. During a transfer, confirm the event log shows incoming handshake, packet,
   correction/rejection, and checksum outcome events.

## Linux (Ubuntu 22.04 or equivalent)

1. Build and run on a Linux host with Flutter desktop dependencies installed.
   Install the PulseAudio/PipeWire utilities `parecord`, `pactl`, and `ffmpeg`
   required by the selected recorder backend.
2. Repeat the Windows device, tone, calibration, and receive checks above.
3. Record the distribution, audio server, selected devices, and any startup,
   latency, or device-switching errors.

## Acoustic transfer acceptance (requires two physical devices)

1. Place two devices about one metre apart in a quiet room. Start **Receive** on
   one device, then send 1 KiB of
   text in Normal mode in each direction and compare exact UTF-8 bytes.
2. Transfer a small file and a 50 KiB file across each supported platform pair.
   Save the received files, compare them byte-for-byte, and confirm the final
   checksum before success is shown.
3. Repeat with conversation-level background noise. Briefly mute the sender or
   obstruct the receiver during transmission to test recovery; cancel a second
   transfer from Send. Confirm retries and failure/cancel states are accurate
   and no incomplete file is reported as successful.
4. Record device/OS versions, mode, distance, room conditions, elapsed time,
   payload goodput, estimated SNR, packet/error metrics, and whether the
   checksum matched. Treat the displayed SNR as an uncalibrated estimate.
