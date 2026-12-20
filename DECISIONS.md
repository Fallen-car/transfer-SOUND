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

- **Decision:** Start with audible 4-FSK at two bits per symbol, using 20 ms,
  2 ms, and 1 ms symbols for Safe, Normal, and Fast (100, 1,000, and 2,000
  nominal raw bit/s at 48 kHz). Use RS(255,223), frame CRC-16, and timing pilots
  every 64 data symbols.
- **Why:** This is a simple pure-Dart baseline that spans the SRS's raw-rate
  target ranges and can be exercised deterministically before audio hardware is
  available. The SNR report is simulation evidence, not a hardware guarantee.
- **Alternatives:** Begin with more complex modulation, native DSP, or no
  forward-error correction. Those add implementation risk before profiling or
  measurements show a need.

## D-010: Reliable transfer defaults

- **Decision:** Use 4,088-byte data chunks, CRC-32/IEEE over the original
  uncompressed payload, three ACK retries, and three repeated Safe-mode copies
  when the return channel is unavailable. Step down after two unacknowledged
  attempts and step up after ten consecutive acknowledged packets.
- **Why:** These bounded defaults fit the frame payload, remain below the fixed
  100 KiB transfer cap, and make the unconfirmed one-way outcome explicit.
- **Alternatives:** Treat an unacknowledged send as success, or use unbounded
  retries. Both could mislead users or leave a session stuck indefinitely.
