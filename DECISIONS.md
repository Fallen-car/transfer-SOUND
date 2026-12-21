# Sound Modem Decisions

Decisions are based on the supplied SRS. Ambiguities are resolved conservatively
in favor of offline operation, transfer integrity, and small dependencies.

## D-001: The SRS governs product behavior

- **Decision:** Preserve the SRS's offline, acoustic-only transfer, platform,
  size, privacy, and integrity constraints.
- **Why:** The SRS is explicitly the source of truth and its requirements are
  non-negotiable.
- **Alternatives:** Add cloud-connected capabilities or support extra platforms;
  both are out of scope and risk violating the offline/privacy requirements.

## D-002: GPT preference does not add a cloud model to the app

- **Decision:** Interpret the request to use GPT models as a preference for
  GPT-family coding assistance where the available environment permits it.
  Do not call GPT APIs from Sound Modem.
- **Why:** A hosted GPT feature would require network access, transmit user
  content off-device, introduce credentials/cost, and conflict with the SRS's
  no-server/no-data-leaves-device requirements. GPT is not needed for acoustic
  modulation or decoding.
- **Alternatives:** Add an optional hosted assistant or make GPT process message
  content. These violate the stated product constraints. A local language model
  is also not justified by the SRS and would increase app size and resource use.

## D-003: Pure Dart core first

- **Decision:** Implement protocol and DSP as Flutter-independent Dart libraries
  before considering native FFI.
- **Why:** This follows the SRS architecture and keeps the core testable on the
  current host. Native code will only be justified by measured performance.
- **Alternatives:** Start with C/C++/Rust FFI. This increases platform and build
  complexity before a performance need is measured.

## D-004: Conservative platform claims

- **Decision:** Build and test Windows in this environment, and attempt Android
  builds where the installed SDK permits. Do not claim Android device, Linux,
  or audio hardware support without suitable hosts and real-device tests.
- **Why:** The current host is Windows; no Android device or Linux host is
  available. Android APK builds have succeeded, but `flutter doctor` still
  reports license status as unknown and no device run was possible.
- **Alternatives:** Treat a successful pure-Dart test as evidence of platform
  audio/build support. That would overstate what was actually tested.

## D-005: GPT model selection is not controlled by project source

- **Decision:** Do not add a dependency, API key, or configuration setting for
  selecting a hosted GPT model; model availability is controlled by the coding
  environment, not this Flutter application.
- **Why:** The request names a preference but the runtime does not expose a
  model-selection control in this task, and the application must remain offline.
- **Alternatives:** Store model credentials or route user messages to a model;
  both violate privacy/offline constraints.

## D-006: New workspace and Git branch

- **Decision:** Initialize Git in this project folder and use a `dev` branch,
  keeping the supplied SRS unchanged.
- **Why:** The folder contained only the specification and no existing Git
  repository.
- **Alternatives:** Work unversioned or commit generated implementation onto the
  default branch; these contradict the task's requested workflow.

## D-007: Honest pre-transport UI

- **Decision:** Keep sending/listening actions disabled until an audio transport
  is connected. Show an explicit not-ready state instead of simulating a
  transfer.
- **Why:** The SRS requires that success mean final checksum verification and
  that the app never report unverified delivery.
- **Alternatives:** Present a simulated success in the production UI. That would
  be misleading and make future acceptance testing unreliable.

## D-008: Estimate basis

- **Decision:** Use the SRS's representative target rates (Safe 200 bit/s,
  Normal 900 bit/s, Fast 3,000 bit/s) for a payload-only estimate, and label it
  as approximate and unmeasured.
- **Why:** This provides useful preparation feedback without inventing measured
  throughput. The estimate remains payload-only and does not model measured
  protocol overhead, retries, or compression.
- **Alternatives:** Hide all estimates or claim actual speed values. The former
  loses useful feedback, while the latter is unsupported by measurements.

## D-009: Initial M2 modem parameters

- **Decision:** Use audible 4-FSK at two bits per symbol for Safe and Normal,
  and 8-FSK at three bits per symbol for Fast. Use 20 ms, 2 ms, and 1 ms
  symbols (100, 1,000, and 3,000 nominal raw bit/s at 48 kHz). Use
  RS(96,64), byte-interleave codewords to spread burst errors, frame CRC-16,
  and timing pilots every 64 data symbols.
- **Why:** This is a simple pure-Dart baseline that spans the SRS's raw-rate
  target ranges and can be exercised deterministically before audio hardware is
  available. The SNR report is simulation evidence, not a hardware guarantee.
- **Alternatives:** Begin with more complex modulation, native DSP, or no
  forward-error correction. Those add implementation risk before profiling or
  measurements show a need.

## D-010: Reliable transfer defaults

- **Decision:** Use 1,024-byte data chunks (the frame limit is 4,088 bytes),
  CRC-32/IEEE over the original
  uncompressed payload, three ACK retries, and three repeated Safe-mode copies
  when the return channel is unavailable. Step down after two unacknowledged
  attempts and step up after ten consecutive acknowledged packets.
- **Why:** These bounded defaults fit the frame payload, remain below the fixed
  100 KiB transfer cap, and make the unconfirmed one-way outcome explicit.
- **Alternatives:** Treat an unacknowledged send as success, or use unbounded
  retries. Both could mislead users or leave a session stuck indefinitely.

## D-011: M4 audio backend versions

- **Decision:** Use `record` 6.1.2 for PCM microphone streams and
  `flutter_soloud` 4.0.0 for PCM playback on the current SDK. The resolved Linux
  `record_linux` implementation captures raw PCM with `parecord`; Linux
  deployments must provide PulseAudio/PipeWire tools (`parecord`, `pactl`, and
  `ffmpeg` as documented by the package).
- **Why:** Pub.dev lists the recorder for Android, Windows, and Linux, and the
  SoLoud 4.0.0 release lists all three targets. Newer `record` releases require
  Dart 3.12+, while SoLoud 5.2+ conflicts with Flutter 3.41.6's pinned `meta`
  version, so those versions cannot resolve in this environment. The recorder's
  6.1.2 feature matrix does not list Linux PCM streaming; its locked Linux
  implementation does expose raw PCM streaming, so this path remains a
  platform-specific risk pending CI/Linux hardware verification.
- **Alternatives:** Raise the project's Flutter/Dart baseline or write custom
  native capture/playback plugins. Both expand the platform scope before the
  resolved backend has been built and tested.

## D-012: Android release packaging

- **Decision:** Keep the normal universal APK available for convenience, but
  use ABI-split APKs for distribution when package size matters.
- **Why:** The universal release APK measured 53.1 MiB, over the SRS's 50 MB
  size target. ABI-specific release APKs measured 15.3–20.2 MB. Installed
  application size has not been measured, so the APK result is not presented as
  an installed-size measurement.
- **Alternatives:** Remove audio/plugin functionality to reduce the universal
  package before measuring ABI-specific outputs. This would compromise the
  required audio implementation without evidence that installed size exceeds
  the target.

## D-013: Live audio monitor is not a transfer decoder

- **Decision:** Let Receive start and stop real microphone capture and display
  raw waveform/input level, but do not parse or persist captured samples as
  transfer data until the demodulator and checksum-verified transfer path are
  connected.
- **Why:** The audio I/O adapter is independently useful for permission and
  calibration checks, while the app must not imply a received transfer or
  success before final CRC-32 verification.
- **Alternatives:** Show synthetic progress or treat microphone activity as
  reception. Either would be misleading and could lose user data.

## D-014: File selection remains size-bounded

- **Decision:** Use `file_picker` 10.3.10 for native single-file selection on
  Android, Windows, and Linux. Request a read stream rather than loading file
  contents eagerly, and reject files larger than 102,400 bytes before any
  transmission is possible.
- **Why:** The package version supports the project's Flutter/Dart baseline
  and all three required platforms. Streaming avoids reading an arbitrarily
  large selected file into memory just to validate its size.
- **Alternatives:** Load bytes immediately or use a platform-specific picker.
  Eager reads can cause unnecessary memory use; custom pickers duplicate
  platform behavior. Transfer remains disabled until the acoustic link is
  integrated.

## D-015: Make audio packets explicitly length-delimited

- **Decision:** Prefix each RS-protected protocol frame with three identical
  8-byte CRC-16-protected headers sent in Safe MFSK. Decode each copy, accept
  a valid matching majority, and use the earliest aligned training start. The
  header declares the body mode and uncoded frame length; 300 ms silent guards
  separate the header group and body and end the packet.
- **Why:** The modem demodulator needs an expected byte length, while the
  protocol frame length is not readable until after Reed-Solomon decoding.
  Declaring its uncoded size first lets the receiver calculate the codeword
  count without guessing, and the header CRC rejects corrupted lengths.
- **Alternatives:** Guess every possible body length or infer it from audio
  duration. Both require repeated demodulation and are more sensitive to noise,
  leading silence, and clock drift. Incremental sample-stream framing and a
  software `TransferLink` have since been added; neither constitutes hardware
  validation.

## D-016: Keep transfer history local and metadata-only

- **Decision:** Store transfer history as append-only JSONL in the platform
  application-support directory. Persist transfer metadata and outcome only;
  never store message or file contents. A completed entry is accepted only
  when the final checksum is verified.
- **Why:** The SRS requires offline operation and checksum-gated success, while
  a small append-only file avoids a database dependency and keeps payloads out
  of local history.
- **Alternatives:** Store payloads in the history database or report all
  attempted sends as successful. Both retain unnecessary user content or
  misrepresent delivery integrity.

## D-017: Run live packet DSP in a persistent isolate

- **Decision:** The audio `TransferLink` uses a persistent pure-Dart isolate
  for packet encoding and incremental stream decoding. Keep the worker
  independent of Flutter and surface worker/audio failures to the link.
- **Why:** The SRS requires DSP away from the UI thread to avoid audio glitches.
  A persistent worker avoids starting an isolate for every audio chunk.
- **Alternatives:** Run DSP synchronously in the UI isolate or spawn an isolate
  per chunk. The first can block UI/audio handling; the second adds avoidable
  startup and data-copy overhead. Real-device latency and backlog behavior
  still require hardware measurement.

## D-018: Gate received content and history on final checksum verification

- **Decision:** Connect Receive to the isolated `AudioTransferLink`; display
  received text and offer file saving only after the receiver produces a
  checksum-verified receipt. Record only transfer metadata in local history.
- **Why:** The SRS defines success by the final checksum and prohibits data from
  leaving the device. Showing or saving partial content risks presenting
  corrupted data as complete; storing payloads in history is unnecessary.
- **Alternatives:** Display chunks as they arrive or record content in history.
  Both weaken the integrity and local-data guarantees.

## D-019: Use the native save dialog for received files

- **Decision:** Save verified files through `file_picker`'s native save dialog,
  pass the verified bytes directly, and reduce the remote name to a basename
  before using it as a suggested filename.
- **Why:** The dialog lets users choose the destination on Android and desktop
  without writing remote-controlled paths directly. Sanitizing the suggestion
  avoids path-like names being treated as local paths.
- **Alternatives:** Automatically write to a fixed directory or trust the full
  remote name as a path. Automatic writes hide the destination; trusting the
  name risks an unsafe save target.

## D-020: Compute receive spectrogram bands in the DSP isolate

- **Decision:** Analyze 16 fixed frequency bands with a windowed Goertzel
  estimator inside the persistent audio worker, then render the recent dBFS
  bands as a spectrogram beside the raw waveform.
- **Why:** The SRS requires both waveform and spectrogram feedback, while
  keeping spectral work off the UI isolate protects capture responsiveness.
  The visualization shows measured per-band signal levels; it does not claim
  calibrated SNR or bit-error rates.
- **Alternatives:** Compute spectral levels synchronously in the widget or infer
  SNR/BER from raw microphone level. UI-side analysis competes with rendering;
  those inferred metrics would not be measurements.

## D-021: Report decoder and sender-response telemetry honestly

- **Decision:** Count Reed-Solomon symbols actually corrected by the packet
  decoder, packets rejected by the stream decoder, and sender responses that
  were missing or exceeded their timeout. Do not label these values as BER,
  SNR, or calibrated noise measurements.
- **Why:** These counters are directly observable in the current transport
  and improve the dashboard without implying unmeasured channel quality.
- **Alternatives:** Estimate BER/SNR from decoder outcomes or microphone
  amplitude. Such estimates would not satisfy the SRS's measurement
  requirement and could mislead users.

## D-022: Keep a bounded, local transfer event log

- **Decision:** Show recent timestamped handshake, packet, retry, decoder,
  correction, and outcome events in the active Send and Receive dashboards.
  Keep at most 100 entries in screen memory and do not persist payloads or
  event history to transfer history.
- **Why:** The SRS requires a live terminal-style event log, and bounding it
  avoids unbounded UI memory use during long sessions. Existing transfer
  history remains metadata-only.
- **Alternatives:** Persist every event indefinitely or omit the log until all
  channel-quality metrics exist. Persistent logs add retention/privacy scope;
  the dashboard can expose directly observed events now without inventing
  unmeasured channel quality.

## D-023: Estimate SNR from decoded MFSK tone bins

- **Decision:** Estimate packet SNR as selected-tone power minus average
  off-tone power, adjusted for symbol-window processing gain. Average the
  packet estimates for the current link and label them as estimates; do not
  present them as calibrated noise-floor measurements.
- **Why:** The modem has direct access to per-tone energy during demodulation.
  The estimate remained within 6 dB of synthetic white-noise SNRs at 5, 15,
  and 24 dB across Safe, Normal, and Fast modes, without adding UI-isolate DSP.
- **Alternatives:** Infer SNR from microphone RMS level or report the
  simulator's configured SNR as if measured by the receiver. Neither measures
  the receiver's tone discrimination, and the simulator value is not available
  to the production app. Real acoustic accuracy remains to be validated.

## D-024: Repair the existing headless core

- **Decision:** Keep and repair `lib/dsp`, `lib/protocol`, the packet codec,
  worker, and deterministic simulation modules. Do not rewrite them for P1.
- **Why:** A fresh `flutter test`, `flutter analyze`, SNR report, and exact
  100 KiB audio-transfer report all passed. The architecture has a clean
  Flutter-free core and a persistent isolate worker. The main need is stronger
  randomized stress coverage and honest acceptance evidence, not a rewrite.
- **Alternatives:** Replace the core with a new native or Dart implementation.
  This would discard verified behavior and add build/platform risk before the
  existing failures are characterized.

## D-025: Keep the audio adapter and link, but treat hardware as unverified

- **Decision:** Keep `PlatformAudioAdapter` and `AudioTransferLink` as the
  platform integration surface. Repair lifecycle/error handling where tests
  expose failures, but do not claim real hardware support from software tests.
- **Why:** The adapter and link pass PCM, capture, playback-failure, timeout,
  and software-duplex tests. Windows debug build/run and Android debug/release
  builds pass. No physical microphone/speaker or Linux host was available.
- **Alternatives:** Rewrite audio I/O around a new native backend. This is not
  justified until hardware measurements identify a concrete backend failure.

## D-026: Keep UI modules and refactor only around verified behavior

- **Decision:** Keep the existing Home, Send, Receive, History, and Settings
  screens. Refactor large screens only when a P1/P2 behavior requires it.
- **Why:** Their widgets and integration paths pass the current test suite.
  The main gaps are missing requirements and incomplete telemetry, not a
  fundamentally unusable UI.
- **Alternatives:** Rewrite the UI before the core is stress-tested. This would
  add churn without improving transfer reliability.

## D-027: Chat and notifications are missing modules

- **Decision:** Do not preserve the chat placeholder as a partial
  implementation. Implement chat transport after P1/P2 are stable. Implement
  notifications/background services only after their platform support is
  verified.
- **Why:** Chat has no transport, queue, session, or status logic. Notification
  code and platform declarations are absent. P1/P2 reliability is the highest
  priority and should not be blocked by later milestone work.
- **Alternatives:** Add UI-only chat or notification stubs. These would create
  misleading readiness claims and violate the SRS's functional requirements.

## D-028: P1 acceptance uses a randomized headless harness

- **Decision:** Add a Flutter-free, deterministic seeded channel harness for
  P1. Report packet success and intact-transfer success for Safe, Normal, and
  Fast across SNR, echo, volume, clock drift, and packet-loss cases.
- **Why:** The existing reports are deterministic and useful but limited:
  most report cells have only five trials, and the 100 KiB transfer is one
  trial. P1 needs repeatable randomized evidence before the transfer
  implementation is changed.
- **Alternatives:** Trust the existing single-run reports or add UI-level
  tests. Neither provides the required independent headless stress evidence.

## D-029: Allow negative clock-drift length margin

- **Decision:** Let MFSK demodulation accept a frame whose received sample
  count is up to 2,500 ppm shorter than the nominal length.
- **Why:** The P1 seeded harness found valid frames rejected before decoding
  when negative clock drift shortened the waveform. Timing pilots already
  locate long-frame symbol boundaries, so the nominal-length check should
  allow the declared drift margin rather than reject the frame.
- **Alternatives:** Increase only the preamble or retry every shortened frame.
  Those would hide the length-check bug without improving actual timing
  recovery.

## D-030: Stress 100 KiB transfers with deliberate request and ACK loss

- **Decision:** Add a seeded P2 harness that sends 100 KiB through generated
  MFSK audio packets, drops three data-frame attempts and one ACK response per
  trial, and requires exact-byte reconstruction plus final CRC-32.
- **Why:** The existing one-trial test was useful but did not provide repeated
  evidence for request loss, ACK loss, duplicate handling, and retry recovery.
  The harness remains Flutter-free and reports every trial's outcome.
- **Alternatives:** Trust the existing single drop/retry test or use only
  in-memory protocol frames. The former lacks repeated evidence; the latter
  does not exercise the audio packet codec and channel.

## D-031: Keep the audio adapter and require a same-device loopback gate

- **Decision:** Keep `PlatformAudioAdapter` behind `AudioAdapter` and require
  a same-device speaker-to-microphone loopback checklist before claiming real
  audio support.
- **Why:** The adapter, PCM conversion, calibration lifecycle, and software
  duplex link are tested. Real device latency, AGC, clipping, privacy prompts,
  and audio-server behavior remain unverified.
- **Alternatives:** Promote software loopback or a fake adapter to real hardware
  evidence. That would overstate platform readiness and could hide device
  failures.
