# Software Requirements Specification: Sound Modem

**Version:** 1.0 (Draft) | **Platforms:** Android, Windows, Linux | **Framework:** Flutter (Dart) + native DSP core

## 1. Introduction

### 1.1 Purpose

This document specifies the requirements for **Sound Modem**, a cross-platform app that sends small files and text between two devices using only sound. It works like the old dial-up modem: one device plays an audio signal through its speaker, the other listens through its microphone and decodes it. No Bluetooth, Wi-Fi, mobile data, or internet is used.

### 1.2 Scope

The app lets a user pick a text message or a small file, transmit it as audio, and receive it on another device running the same app. It shows live transfer details (speed, remaining size, errors, noise) in a clean retro-style interface. It is intended for short, small transfers (up to 100 KB), not bulk data. iOS and macOS are out of scope.

### 1.3 Definitions

- **Modem:** modulator/demodulator, converts bits to sound and back.
- **FSK / MFSK:** Frequency-Shift Keying / Multi-FSK, encoding bits as tones.
- **FEC:** Forward Error Correction (e.g. Reed-Solomon).
- **SNR:** Signal-to-noise ratio.
- **BER:** Bit error rate.
- **ARQ:** Automatic repeat request (resend lost packets).

### 1.4 Intended Users

People who need to move a small piece of data between nearby devices when no network is available: a Wi-Fi password, a note, a contact, a small document, or just for fun.

## 2. Overall Description

### 2.1 Product Perspective

A standalone, offline, peer-to-peer app. No server, account, or cloud component exists.

### 2.2 Product Functions (summary)

1. Send a small file (up to 100 KB) or text as sound, including a chat-style text sender.
2. Receive and decode sound into text or a file.
3. Show live transfer statistics and a signal visualization.
4. Detect and correct errors; resend corrupted packets.
5. Notify the user about transfer events.
6. Keep a history of transfers.
7. Provide a retro-styled, animated, easy interface.

### 2.3 Operating Environment

| Platform | Minimum | Audio I/O |
| --- | --- | --- |
| Android | 8.0 (API 26) or newer | Built-in speaker and mic |
| Windows | 10 (64-bit) or newer | Speakers/mic, headset |
| Linux | Ubuntu 22.04 or equivalent (X11/Wayland, PulseAudio or PipeWire) | Speakers/mic |

### 2.4 Constraints

- Only audio hardware may carry the data. No other radio or network may be used for transfer.
- Phone and laptop speakers and mics have limited frequency response. The default mode must use the **audible range (about 1 kHz to 8 kHz)**. Ultrasonic mode (above 17 kHz) is optional and experimental because many devices cannot reproduce or capture it.
- Realistic throughput is low (see section 5.1). Files are limited to a small maximum size.
- Android and desktop audio APIs differ, so the DSP core should be shared (Dart FFI to a C/C++ or Rust library, or pure Dart with isolates) and only audio capture/playback adapted per platform.

### 2.5 Assumptions

- Devices are within about 1 metre of each other (up to 3 m in quiet rooms).
- Both devices run a compatible version of the app.
- The user grants microphone permission.

## 3. User Interface Requirements

### 3.1 Design Language: “Clean Old-School”

- **Theme:** retro terminal / early-90s modem look. Default palette: dark charcoal background with phosphor green text (alternate themes: amber, white-on-blue, light paper).
- **Typography:** monospaced pixel-style font for numbers and labels; one readable fallback font for body text.
- **Components:** chunky bordered buttons with a pressed state, LED indicators, segmented digit displays, and a status bar that looks like a classic modem panel.
- **Layout:** large touch targets on Android, resizable window on Windows and Linux with a sensible minimum size (about 480 x 640).
- **Simplicity:** the main flow must be doable in three taps: choose Send or Receive, pick content, press the big button.

### 3.2 Screens

1. **Home:** three large buttons (SEND, RECEIVE, TEXT CHAT), a small history link, a settings link.
2. **Send:** text box or file picker, size check, estimated time, mode selector (Fast, Normal, Safe), volume warning, START button.
3. **Receive:** big LISTEN button, live noise meter, waiting-for-signal animation.
4. **Transfer (shared by both):** the live dashboard described in section 3.3.
5. **Result:** success or failure summary, Save / Open / Share / Retry buttons.
6. **History:** list of past transfers with status, size, time, and speed.
7. **Settings:** theme, sound effects, default mode, frequency range, save folder, notifications, language, about.

### 3.3 Live Transfer Dashboard

During any transfer, the following must be visible and update at least 4 times per second:

| Item | Description |
| --- | --- |
| Progress bar | Retro segmented bar plus percentage |
| Data remaining | e.g. “12.4 KB of 40.0 KB left” (B / KB / MB, auto-scaled) |
| Data transferred | Bytes sent or received so far |
| Current speed | bits/s and bytes/s |
| Average speed | Over the whole transfer |
| Time | Elapsed and estimated time remaining |
| Packets | Total, OK, failed, resent |
| Errors | CRC failures, corrected symbols (FEC), lost packets, timeouts, current BER estimate |
| Noise | Noise level in dBFS, SNR in dB, with a colour-coded meter (good / fair / poor) |
| Signal quality | 0 to 100 percent link-quality score |
| Waveform | Live oscilloscope view of the audio |
| Spectrum | Live frequency bars or a scrolling spectrogram showing the data tones |
| Mode | Current modulation mode and carrier frequencies |
| Handshake state | Idle, Calling, Handshake, Transferring, Verifying, Done, Failed |
| Event log | Scrolling terminal-style log with timestamps (e.g. “Packet 14 CRC fail, resending”) |

The dashboard must adapt: compact on phones (key figures first, details in expandable panels), and multi-panel on desktop.

### 3.4 Animations and Small Details

- Dial-up style **connecting animation** with blinking LEDs during handshake.
- Optional **modem sound effects** (handshake screech sample, soft clicks on buttons), all toggleable.
- Smooth animated progress bar, counting-up numbers, and pulsing “listening” ring.
- Spectrogram and waveform animated at 30 fps or higher where hardware allows; reduced automatically on low-end devices.
- Typewriter effect for received text.
- Success and failure animations (green check blink, red flicker).
- Haptic feedback on Android (start, finish, error).
- Warning banner when the noise level is too high, with a tip such as “move closer” or “find a quieter place”.
- Short onboarding (3 cards) on first launch; “easter egg” with a classic modem handshake replay.
- Respect the system **reduce motion** setting by switching animations off.

## 4. Functional Requirements

### 4.1 Sending

- **FR-1.** The user shall be able to type or paste text (up to a configurable limit, default 4 KB).
- **FR-2.** The user shall be able to pick a file; the app shall reject files above the maximum size (fixed maximum of 100 KB).
- **FR-3.** The app shall show estimated transfer time before sending, based on the selected mode.
- **FR-4.** The app shall compress data (e.g. zlib or zstd) when it reduces size, and say so.
- **FR-5.** The app shall send a metadata header: file name, size, type, number of packets, checksum, and protocol version.
- **FR-6.** The user shall be able to cancel at any time.
- **FR-7.** The app shall warn if the device volume is too low and offer a test tone.

### 4.2 Receiving

- **FR-8.** The app shall listen continuously after the user taps LISTEN, and auto-detect an incoming preamble.
- **FR-9.** The app shall decode the header and show the sender’s file name and size before the transfer finishes.
- **FR-10.** The app shall verify the final checksum and report the result.
- **FR-11.** The user shall be able to save the file to a chosen folder, copy received text, or discard it.
- **FR-12.** The app shall time out and return to idle if no signal arrives within a configurable period (default 2 minutes).

### 4.3 Protocol and Reliability

- **FR-13.** The protocol shall have: preamble and sync tones, handshake, data packets, and an end-of-transfer packet.
- **FR-14.** Each packet shall have a sequence number, length, and CRC-16 or CRC-32.
- **FR-15.** The app shall use forward error correction (Reed-Solomon or similar) so small errors are corrected without resending.
- **FR-16.** Because the link is acoustic, the system shall support a **return channel**: the receiver replies with short ACK/NACK tones so the sender can resend failed packets (two-way mode). A **one-way broadcast mode** with higher redundancy and repeated packets shall act as the fallback when the return channel is unavailable (for example one side has no usable speaker or mic). Two-way mode is the default.
- **FR-17.** The app shall adapt to conditions: step down to a slower, more robust mode when errors rise, and step up when the link is clean (auto mode).
- **FR-18.** The protocol shall include a version field; incompatible versions shall show a clear message.

### 4.4 Transfer Modes

| Mode | Purpose | Target raw rate (typical) |
| --- | --- | --- |
| Safe | Noisy rooms, heavy redundancy | about 100 to 300 bit/s |
| Normal | Everyday use | about 500 to 1,500 bit/s |
| Fast | Quiet room, close devices | about 2,000 to 4,000 bit/s |
| Ultrasonic (experimental) | Quiet, less annoying sound | about 300 to 1,000 bit/s |

Rates are goals to be validated in testing, not guarantees.

### 4.5 Notifications

Notifications shall be sent through a single abstraction layer with a per-platform implementation.

| Event | Notification |
| --- | --- |
| Listening started (background) | Ongoing notification with a Stop action |
| Incoming signal detected | “Incoming transfer: name, size” |
| Transfer in progress | Progress notification (percentage, speed), updated at most once per second |
| Transfer complete | “Received file.ext (12 KB)” with Open / Save actions |
| Transfer failed | Error summary with a Retry action |
| High noise / low volume | Warning notification |

Platform details:

- **Android:** notification channels, runtime notification permission (Android 13+), a foreground service while sending or receiving so audio continues with the screen off, and a microphone foreground-service type declaration (Android 14+).
- **Windows:** native toast notifications with actions; app shown in the system tray while active.
- **Linux:** desktop notifications through the freedesktop (D-Bus) notification service; optional system tray icon.
- **All:** the user can disable each category in settings, and the app shall respect the OS do-not-disturb setting.

### 4.6 History and Storage

- **FR-19.** The app shall store a local history (date, direction, name, size, duration, average speed, error counts, result).
- **FR-20.** The user shall be able to delete one or all history entries.
- **FR-21.** Received files shall be saved only where the user chooses; default is the app’s downloads folder.

### 4.7 Settings

Theme, animation level, sound effects, default mode, frequency band, notification categories, save location, history retention, and a calibration test (play and listen to a test sequence to measure the link quality).

### 4.8 Extra Features (optional, later)

- Share text/QR-like “sound code” for tiny payloads (Wi-Fi passwords, URLs).
- Saved quick messages (templates) for the text sender.
- Export transfer log.
- Multi-language UI.

### 4.9 Text Sender (Chat Mode)

A chat-style screen lets two users type short messages and send them back and forth over sound, with live delivery status.

- **FR-22.** The Home screen shall offer a TEXT CHAT button that opens a chat screen: a scrolling message list in terminal style (sent on the right, received on the left), a text input box, and a SEND button.
- **FR-23.** Each chat message shall be limited to 500 characters (about one short transmission). Longer text shall be sent from the Send screen (up to 100 KB).
- **FR-24.** Each sent message shall show a status: Queued, Transmitting, Sent, Delivered (confirmed by ACK from the other device), or Failed with a tap-to-resend action. In one-way fallback mode, the status shall stop at “Sent (unconfirmed)”.
- **FR-25.** A chat session shall start with a short handshake (“call”) that exchanges a session ID, so stray sounds from other sources are ignored. A HANGUP button ends the session.
- **FR-26.** Both devices shall listen while idle and transmit in turns (half-duplex). Before sending, the app shall check that the channel is quiet and, on a collision, wait a random back-off and retry.
- **FR-27.** The user shall be able to queue several messages; they are sent in order.
- **FR-28.** A compact status strip (speed, noise, errors, signal quality) shall stay visible at the top of the chat and expand to the full dashboard of section 3.3.
- **FR-29.** Animations: a modem-style “transmitting” indicator with a mini waveform, a typewriter effect for incoming messages, and a soft click sound (toggleable) on send and receive.
- **FR-30.** Incoming messages shall trigger a notification (with a Reply action on Android and Windows) when the app is in the background, as in section 4.5.
- **FR-31.** Chat messages shall be saved in History, can be copied, and can be deleted individually or all at once.

## 5. Non-Functional Requirements

### 5.1 Performance

- Audio sample rate: 44.1 kHz or 48 kHz, 16-bit mono.
- Decoding shall run in real time on a mid-range phone (about 2019 or newer) with CPU use under 30 percent.
- Dashboard values shall refresh at least 4 times per second without audio glitches (UI and DSP run on separate isolates or threads).
- Synchronization shall lock onto a valid preamble within 2 seconds in normal conditions.
- Target packet success of at least 95 percent at SNR of 15 dB or better in Normal mode; the file must still arrive intact (via FEC and resend) in at least 99 percent of tests under those conditions.

### 5.2 Reliability

- A completed transfer shall always be checksum-verified; corrupted files shall never be reported as success.
- The app shall recover gracefully from interruptions (phone call, app in background, audio device change, headset plugged in).

### 5.3 Usability and Accessibility

- Main task completed by a first-time user in under 1 minute, without reading help.
- Text contrast meets WCAG AA; colour is never the only indicator (icons and labels accompany colour-coded states).
- Support for screen readers, scalable fonts, and keyboard navigation on desktop.

### 5.4 Security and Privacy

- The microphone shall only be active while the user is in Receive or Listen mode, and a clear on-screen indicator shall be shown.
- No audio is recorded to disk, and no data leaves the device.
- No analytics or network permissions are required (the Android manifest shall not request INTERNET).
- No encryption is used; data is sent as plain audio. Note that sound can be overheard by anyone nearby; the UI shall state this.

### 5.5 Portability and Maintainability

- Single Flutter codebase with a shared, well-tested DSP/protocol core and thin platform adapters for audio and notifications.
- Modular layers: UI, state management (e.g. Riverpod or Bloc), protocol, DSP, platform services.
- Unit tests for the protocol, FEC, and DSP; integration tests using recorded and simulated noisy audio; CI builds for all three platforms.

### 5.6 Resource Use

- Installed size under 50 MB on Android; idle memory under 150 MB.
- Battery: foreground service active only during transfers.

## 6. System Architecture (High Level)

1. **UI layer (Flutter):** screens, theme, animations, painters for waveform and spectrogram.
2. **State layer:** transfer session state machine (Idle, Calling, Handshake, Transferring, Verifying, Done, Failed).
3. **Protocol layer:** framing, CRC, FEC, compression, ACK/NACK, mode adaptation.
4. **DSP layer:** modulator (e.g. MFSK or OFDM), demodulator, sync detection, noise and SNR estimation, FFT.
5. **Audio I/O adapter:** low-latency capture and playback per platform (Android, Windows, Linux).
6. **Platform services:** notifications, foreground service, tray, file access, permissions.
7. **Storage:** local database (e.g. SQLite) for history and settings.

Suggested packages to evaluate: a low-latency audio plugin or custom FFI audio backend (for example miniaudio), `flutter_local_notifications`, `permission_handler`, `file_picker`, `path_provider`, `window_manager`, `tray_manager`, `sqflite` or `drift`. Package platform support must be verified at implementation time.

## 7. Platform-Specific Requirements

**Android**

- Permissions: RECORD\_AUDIO, POST\_NOTIFICATIONS, foreground service (microphone type); no INTERNET permission.
- Handle audio focus and interruptions; keep the CPU awake during transfers.
- Scoped storage for saving files.

**Windows**

- Distributed as MSIX or installer; uses WASAPI for audio.
- Handle microphone privacy permission prompt and device switching.

**Linux**

- Distributed as AppImage, Snap, or Flatpak; audio through PulseAudio or PipeWire.
- Flatpak/Snap sandbox must grant microphone access.

## 8. Testing and Acceptance Criteria

1. Send and receive text of 1 KB between two Android phones in a quiet room, intact on first try.
2. Send a 50 KB file between each platform pair (Android to Windows, Windows to Linux, Linux to Android, and the reverse), checksum identical.
3. Transfer completes with background noise at about 55 dB (normal conversation level), possibly slower, with correct data.
4. The dashboard shows all items in section 3.3 and they update correctly during a deliberately noisy transfer.
5. Notifications appear correctly for every event in section 4.5 on all three platforms.
6. Cancelling, interruptions, and app backgrounding never corrupt a saved file.
7. All animations can be switched off and the app remains fully usable.

## 9. Risks and Open Questions

| Risk | Mitigation |
| --- | --- |
| Speaker and mic differences between devices cause poor links | Calibration test, adaptive modes, strong FEC |
| Echo and room reverb | Preamble training, guard intervals, equalization |
| Low throughput frustrates users | Show honest time estimates, compress, limit file size |
| Ultrasonic not supported by many devices | Keep it optional and detect failure automatically |
| Background audio rules on Android | Foreground service with correct declarations |
| Differing Linux audio stacks | Test on PulseAudio and PipeWire, provide fallback |

Decisions: two-way (ACK) transfer is the default with one-way fallback; no encryption; 100 KB maximum size; iOS and macOS are out of scope. Open question: should one-to-many broadcast be added later?

## 10. Future Enhancements

Broadcast to multiple receivers, transfer of multiple files, QR plus sound hybrid pairing, custom themes, and a plug-in system for new modulation schemes.
