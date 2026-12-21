# Sound Modem Development Plan

This plan is written for an AI coding agent to execute in order. Complete one
phase at a time, run the phase's validation commands, and update the phase
status in this file before starting the next phase.

## Required execution rules

- Preserve the existing pure-Dart protocol/DSP core and checksum-gated success
  behavior.
- Do not claim real hardware, calibration, or reliability until the matching
  test or device check exists.
- Never store message or file contents in history.
- Never show or save received content before the final checksum verifies.
- Use structured errors and explicit states. Do not add broad catches,
  silent fallbacks, or success-shaped error handling.
- Keep platform-specific code behind Dart interfaces.
- Add focused tests for every behavior change.
- Run `flutter test`, `flutter analyze --fatal-infos`, and the relevant
  platform build after each phase that changes the affected surface.
- Update directly related documentation and `KNOWN_ISSUES.md`.

## Target architecture

Add these shared abstractions before implementing platform features:

- `AppSettings` and `SettingsStore`
- `AudioSessionCoordinator`
- `AudioLifecycleEvent`
- `ChannelCalibrationResult`
- `TransferTelemetry`
- `StructuredPacketFailure`
- `PlatformServiceBridge`
- `NotificationBridge`
- `TrayBridge`

The existing `AudioAdapter` remains the low-level capture/playback interface.
The new coordinator owns capture/playback state and is the only component
allowed to start or stop listening after lifecycle events.

## Phase 0: Contracts and test scaffolding

### Objective

Define interfaces and test doubles before changing behavior.

### Work

1. Add `lib/services/app_settings.dart` with immutable settings fields:
   - theme
   - selected input device ID
   - selected output device ID
   - output volume
   - preferred transfer mode
   - automatic mode selection
   - notifications enabled
   - background listening enabled
   - low-volume warning threshold
   - excessive-noise warning threshold
   - calibration profile ID
2. Add `lib/services/audio_session_coordinator.dart` with:
   - current session state
   - start, stop, pause, resume, and dispose operations
   - serialized capture/playback transitions
   - explicit recovery state
3. Extend `AudioAdapter` with a non-repeating event stream:
   - permission changed
   - capture interrupted
   - playback interrupted
   - input device changed/lost
   - output device changed/lost
   - audio focus lost/restored
   - phone call started/ended
4. Add test doubles for every lifecycle event and verify no stale start/stop
   operations can overlap.

### Acceptance

- No production code uses a raw `startCapture`/`stopCapture` transition outside
  the coordinator.
- Every lifecycle event has a deterministic test.
- `flutter test` and `flutter analyze --fatal-infos` pass.

## Phase 1: Persist settings

### Objective

Persist user choices and restore them safely.

### Work

1. Add `lib/storage/settings_store.dart`.
2. Store settings as versioned JSON in the application-support directory.
3. Use an atomic write: write a temporary file, flush, then rename.
4. Add schema migration from missing/old settings to the current version.
5. Validate every enum, range, and device ID before applying it.
6. Wire `SoundModemApp` to load settings before the first UI frame.
7. Persist:
   - theme
   - selected input/output device
   - output volume
   - preferred mode
   - auto-mode
   - notification switches
   - background listening
   - warning thresholds
   - calibration profile ID
8. Update `SettingsScreen` to load/save through the store.
9. If a persisted device no longer exists, keep the setting but show a visible
   warning and fall back to the system default for the current session.

### Acceptance

- Restarting the app restores settings.
- Corrupt settings do not crash the app and are reported.
- Atomic-write and migration tests pass.
- Invalid values are rejected.
- Device fallback is explicit.

## Phase 2: History schema, complete fields, and deletion

### Objective

Make history complete without storing payloads.

### Work

1. Upgrade `TransferHistoryEntry` to schema version 2.
2. Add fields:
   - startedAt
   - durationMilliseconds
   - averageSpeedBytesPerSecond
   - originalSize
   - transmittedSize
   - mimeType
   - compressed
   - checksum
   - timeoutCount
   - failedPacketCount
   - rejectedPacketCount
   - correctedSymbolCount
   - measuredNoiseFloorDbfs
   - measuredSnrDb
   - qualityScore
   - errorCategory
3. Preserve the existing schema v1 reader and migrate v1 records on load.
4. Populate fields from `TransferResult`, receive telemetry, and the active
   channel calibration.
5. Add `delete(id)` and `deleteAll()` to `TransferHistoryStore`.
6. Rewrite JSONL safely using a temporary file and atomic rename.
7. Add delete-one and delete-all actions to `HistoryScreen`.
8. Require confirmation for delete-all.
9. Display duration, average speed, retry/failure counts, mode, checksum state,
   quality, and error category.

### Acceptance

- Existing v1 history loads and migrates.
- Delete-one and delete-all are durable.
- A failed rewrite leaves the old history intact.
- No message/file content is ever serialized.
- Tests cover every schema field and status invariant.

## Phase 3: Received metadata, copy, discard, and warnings

### Objective

Make received content explicit and controllable.

### Work

1. Add a `_ReceiveMetadataPanel` that shows:
   - name
   - kind
   - MIME type
   - original size
   - transmitted size
   - compressed/uncompressed
   - packet count
   - checksum state
   - transfer mode
   - received-at time
2. For text receipts, add `COPY TEXT` using the clipboard.
3. Add `DISCARD` that clears the receipt and payload from screen memory.
4. Require confirmation before discard.
5. Keep save-file behavior for file receipts.
6. Add low-volume warning:
   - use calibrated microphone level when available
   - otherwise show "volume unavailable" rather than inventing a value
   - warn when the received level is below the configured threshold
7. Add excessive-noise warning:
   - use the calibrated noise floor and live noise estimate
   - warn only after a stable sampling window
   - include a suggested action: move closer, reduce background noise, or
     switch to Safe mode
8. Keep warnings visible in the event log and as a live-region message.

### Acceptance

- Text can be copied only after checksum verification.
- Discard removes the receipt and prevents accidental re-display.
- Metadata is complete and readable at compact widths.
- Low-volume/excessive-noise warnings have deterministic tests.
- No warning claims a calibrated value when calibration is unavailable.

## Phase 4: Strict bounded decompression

### Objective

Prevent decompression bombs and full-output allocation.

### Work

1. Replace `ZLibCodec().decode(result.bytes)` in `PayloadCompression.decompress`
   with a chunked decoder and a bounded output sink.
2. Enforce `maxOutputLength` while decoding.
3. Stop immediately when output exceeds the declared `originalLength` or
   `maxOutputLength`.
4. Verify the exact declared output length after decoding.
5. Return a `FormatException` for:
   - declared length above the limit
   - output overrun
   - truncated/invalid zlib stream
   - length mismatch
6. Add tests with a highly compressible payload, a stream that expands beyond
   the cap, an invalid stream, and a declared-length mismatch.

### Acceptance

- A decompression bomb cannot allocate more than the configured bound.
- The test suite proves output is stopped at the cap.
- Existing valid compression tests pass.

## Phase 5: Structured packet failure categories

### Objective

Separate header, body, CRC, FEC, frame, and timing failures.

### Work

1. Add `PacketFailureKind`:
   - truncated
   - invalidHeader
   - headerCrcMismatch
   - invalidMode
   - invalidFrameLength
   - bodyTruncated
   - fecUncorrectable
   - frameCrcMismatch
   - invalidFrameEnvelope
   - timingPilotMissing
   - staleAck
   - streamLimitExceeded
2. Add `StructuredPacketFailure` with kind, message, packet start sample,
   timestamp, and optional expected/actual values.
3. Change `AudioPacketStreamDecoder` and `AudioPacketCodec` to return structured
   failures instead of only strings.
4. Keep `lastError` as a compatibility string, but make UI/metrics use the
   structured kind.
5. Update event logs and receive metrics to show separate counters.
6. Add tests for every category.

### Acceptance

- Header CRC, body FEC, and frame CRC failures are distinguishable.
- No failure is reported as a generic "invalid packet" when a specific category
  is available.
- The event log and history receive the same category.

## Phase 6: Stale ACK detection and noisy return-channel recovery

### Objective

Prevent an old ACK from confirming a new attempt and improve ACK delivery.

### Work

1. Add a protocol version 2 frame envelope with a 4-byte attempt ID.
2. Preserve a parser for protocol version 1 so existing generated packets can
   be decoded during transition.
3. Include the attempt ID in every ACK/NACK payload.
4. Reject ACK/NACK responses whose:
   - session is wrong
   - frame type or sequence is wrong
   - attempt ID is wrong
   - response is duplicate or stale
5. Add `AudioTransferLink.transmitRepeated(frame, copies)` for ACK/NACK only.
6. Send ACK/NACK three times with a short spacing, while keeping the protocol
   response frame identical.
7. Deduplicate repeated ACK/NACK responses at the sender.
8. Add `staleAckCount` and `duplicateAckCount` telemetry.
9. Add tests for:
   - delayed ACK from attempt 1 arriving during attempt 2
   - duplicate ACK copies
   - ACK copy loss
   - wrong session/type/sequence/attempt ID

### Acceptance

- A stale ACK can never confirm the current attempt.
- A single lost ACK copy does not fail a valid transfer.
- Duplicate ACK copies are ignored.
- Existing protocol tests and the full 100 KB transfer test pass.

## Phase 7: Real channel calibration and measured telemetry

### Objective

Replace synthetic-only SNR/BER assumptions with measured channel data.

### Work

1. Add `lib/audio/channel_calibration.dart`.
2. Add a calibration session that:
   - captures a baseline noise window
   - sends known reference tones over the audible usable band
   - captures the response
   - computes per-frequency signal power and noise floor
   - computes usable frequency range
   - computes microphone/speaker response mismatch
3. Add a known-pattern modem calibration packet:
   - receiver knows the expected data pattern
   - compare demodulated symbols to expected symbols
   - calculate raw symbol/bit errors before FEC
   - calculate corrected symbol/bit errors after FEC
4. Expose `ChannelCalibrationResult`:
   - measuredNoiseFloorDbfs
   - measuredSnrDb
   - rawBer
   - fecCorrectedBer
   - usableMinHz
   - usableMaxHz
   - frequencyResponseDb
   - qualityScore
   - calibratedAt
   - input/output device IDs
5. Keep the current synthetic SNR estimator only as a fallback for diagnostic
   development. It must be labeled `ESTIMATE`.
6. For normal transfers:
   - show `MEASURED SNR` only after calibration
   - show `FEC OBSERVED BER` for corrected bits in successfully decoded
     codewords
   - show `ESTIMATED BER` only when a value is derived from incomplete data
   - never present rejected-frame errors as actual BER
7. Add `TransferTelemetry` fields:
   - receiveStartedAt
   - firstPacketAt
   - finalChecksumAt
   - receivedBytes
   - receiveSpeedBytesPerSecond
   - receiveDurationMilliseconds
   - measuredNoiseFloorDbfs
   - measuredSnrDb
   - qualityScore
   - calibrationState
8. Add receive-side throughput timing and display.
9. Add a 0–100 signal-quality score derived from:
   - calibrated SNR
   - noise floor
   - raw BER
   - rejected packet rate
   - retry rate
   - level margin
10. Define the score formula in code comments and documentation.

### Acceptance

- Calibration uses known reference data and produces exact raw BER.
- No UI label calls a synthetic value "measured".
- Missing calibration shows unavailable, not zero or a guessed value.
- Receive speed is based on timestamps and received payload bytes.
- Quality score tests cover excellent, marginal, and unusable channels.
- A real-device calibration checklist exists in `docs/MANUAL_TESTS.md`.

## Phase 8: Automatic Safe/Normal/Fast selection

### Objective

Select mode from measured channel quality, with user override.

### Work

1. Add `ModeSelectionPolicy`.
2. Use the latest calibration result and live telemetry.
3. Apply conservative thresholds:
   - Safe for low SNR, high raw BER, weak level, or unusable response
   - Normal for moderate quality
   - Fast only for high SNR, low raw BER, and stable recent packets
4. Step down immediately on repeated failures.
5. Step up only after a stable clean-packet window.
6. Add manual override in settings.
7. Display the reason for every mode change in the event log.
8. Persist the user's preferred mode and auto-mode setting.

### Acceptance

- Auto-mode never chooses Fast without measured quality or clean history.
- A noisy channel steps down and stays down.
- A clean channel steps up only after the configured clean window.
- Policy tests cover threshold boundaries.

## Phase 9: Lifecycle and stale audio-state recovery

### Objective

Recover safely from interruptions and device changes.

### Work

1. Make `AudioSessionCoordinator` the only owner of capture/playback state.
2. Handle:
   - phone call start/end
   - app background/foreground
   - Bluetooth device changes
   - microphone disconnect/reconnect
   - speaker disconnect/reconnect
   - permission revoke/grant
   - audio focus loss/restoration
   - system route changes
3. Define state transitions:
   - active -> paused -> resumed
   - active -> stopped with reason
   - failed -> recovery required
4. On a phone call or audio-focus loss:
   - stop playback immediately
   - pause capture
   - preserve transfer state
   - resume only when the user setting permits it and the route is safe
5. On permission loss:
   - stop capture
   - mark the session unavailable
   - never auto-resume without a new permission grant
6. On Bluetooth/device loss:
   - stop the affected operation
   - select the system default only if the setting allows it
   - otherwise show a visible route-selection warning
7. On app background:
   - Android background listening uses the foreground service
   - desktop app continues only if the tray/service setting allows it
   - otherwise stop capture safely
8. Add a stale-operation guard:
   - every start/stop operation has a monotonically increasing session ID
   - an older async completion cannot overwrite a newer state

### Acceptance

- Lifecycle tests prove no capture/playback overlap.
- A stopped old operation cannot restart a newer session.
- Permission loss cannot silently resume.
- Phone-call and audio-focus tests pass.
- The app exposes a clear "recovery required" state.

## Phase 10: Android foreground/background service and notifications

### Objective

Keep listening active in the background and show useful notifications.

### Work

1. Add native Android `SoundModemForegroundService`.
2. Declare:
   - `FOREGROUND_SERVICE`
   - `FOREGROUND_SERVICE_MICROPHONE`
   - `POST_NOTIFICATIONS`
   - microphone permission
   - audio recording permission
3. Create a notification channel.
4. Use the foreground service only while background listening is enabled.
5. Add `PlatformServiceBridge` methods:
   - startForegroundService
   - stopForegroundService
   - updateForegroundNotification
   - getLifecycleEvents
6. Keep the Flutter engine alive for the active session.
7. If the app process is terminated:
   - restore the saved session intent
   - stop safely rather than silently continuing
   - show a notification explaining recovery is required
8. Add local notifications for:
   - listening active
   - transfer started
   - transfer completed
   - transfer failed
   - permission/device warning
9. Do not notify on every packet.
10. Add notification settings and quiet behavior.

### Acceptance

- Android foreground notification appears while background listening is active.
- The service stops on explicit stop.
- Android 13+ notification permission is handled.
- Phone-call/device lifecycle events reach the coordinator.
- Android build and a real-device foreground-service checklist pass.

## Phase 11: Windows/Linux tray integration

### Objective

Provide tray controls and desktop notifications.

### Work

1. Add `TrayBridge` to Dart.
2. Windows:
   - create a native notification-area icon
   - menu: show window, start/stop listening, open settings, quit
   - handle close-to-tray according to settings
   - show native toast notifications
3. Linux:
   - create a GTK status icon/menu or AppIndicator-compatible integration
   - menu: show window, start/stop listening, open settings, quit
   - use libnotify/D-Bus notifications when available
   - handle unavailable notification/tray support explicitly
4. Route tray actions through `AudioSessionCoordinator`.
5. Add platform-channel or native-method bridge tests.
6. Add a desktop integration checklist for:
   - minimize/restore
   - close-to-tray
   - tray action while app is hidden
   - notification permission/support

### Acceptance

- Windows and Linux builds pass.
- Tray menu actions start/stop the same session as UI actions.
- The app can be hidden and restored reliably.
- Unsupported tray/notification features show a clear warning.

## Phase 12: Integration, acceptance, and documentation

### Objective

Prove all requested features work together.

### Work

1. Add end-to-end widget tests for:
   - settings restore
   - history delete
   - receive metadata/copy/discard
   - warnings
   - measured/estimate labels
2. Add protocol tests for:
   - version 2 attempt IDs
   - stale ACK
   - repeated ACK
   - bounded decompression
   - structured failures
3. Add fake-platform tests for:
   - lifecycle transitions
   - permission loss
   - device loss
   - foreground service start/stop
   - tray actions
4. Run full tests and analyzer.
5. Build:
   - Android debug/release
   - Windows debug/release
   - Linux debug/release when the host is available
6. Update:
   - `README.md`
   - `KNOWN_ISSUES.md`
   - `STATUS.md`
   - `docs/MANUAL_TESTS.md`
   - `docs/PROTOCOL.md`
7. Remove outdated synthetic-only claims.

### Acceptance

- Full test suite and analyzer pass.
- Every requested feature has a test or explicit manual checklist.
- No feature is documented as working on hardware without hardware evidence.
- The app builds on every available target.

## Phase status

- [ ] Phase 0: Contracts and test scaffolding
- [ ] Phase 1: Persist settings
- [ ] Phase 2: History schema, complete fields, and deletion
- [ ] Phase 3: Received metadata, copy, discard, and warnings
- [ ] Phase 4: Strict bounded decompression
- [ ] Phase 5: Structured packet failure categories
- [ ] Phase 6: Stale ACK and noisy return-channel recovery
- [ ] Phase 7: Real channel calibration and measured telemetry
- [ ] Phase 8: Automatic mode selection
- [ ] Phase 9: Lifecycle and stale audio-state recovery
- [ ] Phase 10: Android foreground/background service and notifications
- [ ] Phase 11: Windows/Linux tray integration
- [ ] Phase 12: Integration, acceptance, and documentation

