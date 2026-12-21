# Sound Modem Protocol (Current Version)

This document describes protocol version 1 as implemented in the pure-Dart core.
Frames are exchanged by the protocol tests and by the audio `TransferLink` used
in Send and Receive. Automated audio-link results use software loopback; they do
not demonstrate transmission through physical speakers and microphones.

## Frame envelope

All multibyte integers are unsigned and big-endian.

| Field | Size | Description |
| --- | ---: | --- |
| Marker | 2 bytes | ASCII `SM` (`0x53 0x4D`) |
| Version | 1 byte | `1` |
| Type | 1 byte | Frame type listed below |
| Sequence | 2 bytes | Packet/control sequence |
| Payload length | 2 bytes | Payload size, at most 4,096 bytes |
| Payload | Variable | Type-specific |
| CRC-16 | 2 bytes | CRC-16/CCITT over marker through payload |

Frame types: `HELLO` (1), `ACK` (2), `NACK` (3), `METADATA` (4), `DATA` (5),
`END` (6), and `CANCEL` (7). Unsupported frame versions and unknown types are
rejected. The current Reed-Solomon RS(96,64) code is applied by the audio pipeline
around frame bytes; it is not part of this in-memory M3 link.

## Audio packet envelope (implementation prototype)

The pure-Dart `AudioPacketCodec` wraps one protocol frame in a repeated Safe
header and one body burst. A persistent isolate incrementally decodes microphone samples, and the
Send/Receive UI connects the codec to `AudioTransferLink`. Packet generation,
noisy samples, and duplex loopback are automated; real acoustic performance
remains unverified.

The header group always uses Safe MFSK and carries three identical 8-byte
control headers:

| Field | Size | Description |
| --- | ---: | --- |
| Marker | 2 bytes | ASCII `SM` (`0x53 0x4D`) |
| Envelope version | 1 byte | `1` |
| Body mode | 1 byte | MFSK mode index: Safe `0`, Normal `1`, Fast `2` |
| Frame length | 2 bytes | Uncoded `SoundFrame` size, 10–4,106 bytes |
| CRC-16 | 2 bytes | CRC-16/CCITT over the preceding six bytes |

A 300 ms silent guard separates the header group and body; another 300 ms guard
ends the packet. The body is the `SoundFrame` bytes encoded with RS(96,64),
interleaved across codewords, then modulated in the mode declared by the
header. The receiver uses the declared frame length to determine the RS
codeword count, decodes the body, and finally validates the protocol frame's
CRC-16. A damaged or unrecognized header/frame is rejected, not reported as
received.

The body preamble search begins 100 ms before its nominal location to tolerate
sample-clock drift between bursts. The margin is not a substitute for
continuous-stream framing, timing recovery, or device testing. In particular,
the separate Safe-mode header adds substantial airtime and its real-world
reliability and impact on the SRS throughput targets have not been measured.

## Transfer handshake and controls

- `HELLO` sequence 0 carries a 4-byte session ID.
- Every `ACK` or `NACK` carries an 8-byte reference: session ID (4 bytes),
  acknowledged frame type (1 byte), acknowledged sequence (2 bytes), and reason
  (1 byte). A successful ACK has reason 0.
- NACK reasons are: unsupported version (1), invalid payload (2), session
  mismatch (3), invalid metadata (4), invalid sequence (5), conflicting
  duplicate (6), incomplete transfer (7), checksum mismatch (8), and invalid
  state (9).
- The sender permits three retries by default (four total attempts per
  handshake/data/control frame) and validates that each ACK references the
  exact frame and session it sent.
- `CANCEL` carries the 4-byte session ID. It is sent best-effort; cancellation
  never yields a successful or checksum-verified sender result.

## Metadata payload

The `METADATA` frame payload starts with the 4-byte session ID, followed by this
version-1 metadata record:

| Field | Size | Description |
| --- | ---: | --- |
| Schema version | 1 byte | `1` |
| Content kind | 1 byte | `0` text, `1` file |
| Compression flag | 1 byte | `0` uncompressed, `1` zlib |
| Chunk size | 2 bytes | Sender uses 1,024; protocol maximum is 4,088 |
| Original size | 4 bytes | Uncompressed byte count; maximum 102,400 |
| Transmitted size | 4 bytes | Compressed or original byte count |
| Packet count | 2 bytes | `ceil(transmitted size / chunk size)` |
| Final checksum | 4 bytes | CRC-32/IEEE over the original, uncompressed bytes |
| Name length | 2 bytes | UTF-8 byte length, maximum 1,024 |
| MIME type length | 2 bytes | UTF-8 byte length, maximum 255 |
| Name and MIME type | Variable | UTF-8, in that order |

The sender uses zlib only when it makes the payload smaller. A zero-byte transfer
uses zero data packets and still requires the final `END` checksum exchange.

## Data and completion

- `DATA` sequence numbers start at zero. Its payload is session ID (4 bytes),
  byte offset in the transmitted stream (4 bytes), then chunk bytes.
- The receiver validates sequence, offset, expected chunk length, frame CRC,
  duplicate consistency, and session before acknowledging each packet.
- `END` sequence equals packet count. Its payload is session ID and the expected
  CRC-32/IEEE. The receiver only completes after all packets arrive, decompression
  (if used) succeeds, its output matches the declared original size (at most
  100 KiB), and the final checksum matches the reconstructed original bytes.
- A lost packet is retried in two-way mode. Duplicate packets are idempotent.
  Corrupted or incomplete transfers never produce a successful receipt.

## One-way fallback and mode adaptation

Two-way transfer is the default. If no valid handshake ACK arrives after the
configured attempts, the sender can fall back to Safe mode and transmit metadata,
data, and end frames three times by default. The sender reports
`sentUnconfirmed`; it does not claim delivery or checksum verification. The
receiver can still validate and complete the transfer if it receives all needed
frames.

The M3 adaptive controller steps down one mode after two consecutive
unacknowledged attempts and steps up one mode after ten consecutively
acknowledged data packets. It never moves outside Safe, Normal, and Fast. This
controller and mode changes are tested on the simulated link; physical audio
mode negotiation and performance remain unverified pending M4.

The zlib decoder currently validates the declared output size after decoding; it
does not yet enforce a streaming decompression limit. This resource-hardening
item is tracked for M8.
