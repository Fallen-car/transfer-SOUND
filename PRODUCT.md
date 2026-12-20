# Product

<!-- impeccable:product-schema 1 -->

## Platform

adaptive

## Stack

delegated: Flutter and Dart, explicitly specified in the SRS, for Android,
Windows, and Linux.

## Users

People who need to exchange a short message or small file with a nearby device
when no network is available.

## Product Purpose

Sound Modem transfers text and files up to 100 KB between compatible devices
using audible sound, with visible progress and verified delivery.

## Positioning

Offline, local, device-to-device transfer using only speakers and microphones;
no account, server, or network transport.

## Operating Context

Two devices are nearby, typically within one metre (up to three metres in quiet
conditions). Users start a send or receive session and can see the acoustic
link's state. Microphone capture is active only during an explicitly started
receive/listen session.

## Capabilities and Constraints

- Android 8.0+, Windows 10 64-bit+, and Linux (Ubuntu 22.04 equivalent) are in
  scope; iOS and macOS are not.
- Text and small-file transfer, up to 100 KB; chat messages are up to 500
  characters; ordinary text input defaults to a 4 KB limit.
- Audible acoustic transfer is the default. Ultrasonic mode is optional and
  experimental.
- Two-way transfer with acknowledgement is the default; one-way mode is a
  fallback.
- A transfer is successful only after final checksum verification. No
  encryption is used; nearby people may overhear the audio.
- No data leaves the device; no internet permission, analytics, server, or
  account is required.
- UI, session state, protocol, DSP, audio adapters, platform services, and local
  storage are separate layers. Prefer a pure-Dart, headless-testable core first.
- The dashboard is expected to expose progress, speed, remaining/transferred
  data, elapsed/remaining time, packets, errors, signal/noise, waveform,
  spectrum, mode, handshake, and event log.
- One-to-many broadcast is undecided and out of scope for the initial product.
- Inferred from the SRS because the user requested autonomous execution; not
  independently confirmed.

## Product Principles

- Keep all transfer data on the devices and on the acoustic link.
- Never report success without a matching final checksum.
- Make the primary send/receive flow simple enough to complete in roughly three
  taps.
- Report measured performance honestly and separate simulation evidence from
  hardware evidence.

## Accessibility & Inclusion

Support screen readers, scalable text, desktop keyboard navigation, WCAG AA
contrast, non-color status cues, and reduced motion.
