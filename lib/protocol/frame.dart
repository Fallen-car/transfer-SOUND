import 'package:sound_modem/protocol/crc.dart';

enum FrameType {
  hello(1),
  acknowledgement(2),
  negativeAcknowledgement(3),
  metadata(4),
  data(5),
  end(6),
  cancel(7);

  const FrameType(this.value);

  final int value;

  static FrameType parse(int value) {
    for (final type in values) {
      if (type.value == value) return type;
    }
    throw FormatException('Unknown frame type: $value');
  }
}

class SoundFrame {
  SoundFrame({
    required this.type,
    required this.sequence,
    required List<int> payload,
    this.version = currentVersion,
  }) : payload = List<int>.unmodifiable(payload) {
    if (version < 0 || version > 0xFF) {
      throw RangeError.range(version, 0, 0xFF, 'version');
    }
    if (sequence < 0 || sequence > 0xFFFF) {
      throw RangeError.range(sequence, 0, 0xFFFF, 'sequence');
    }
    if (payload.length > maxPayloadLength) {
      throw RangeError.range(
        payload.length,
        0,
        maxPayloadLength,
        'payload.length',
      );
    }
    for (final byte in payload) {
      if (byte < 0 || byte > 0xFF) {
        throw RangeError.range(byte, 0, 0xFF, 'payload byte');
      }
    }
  }

  static const int currentVersion = 1;
  static const int maxPayloadLength = 4096;
  static const List<int> _magic = [0x53, 0x4D];
  static const int _headerLength = 8;
  static const int _trailerLength = 2;

  final int version;
  final FrameType type;
  final int sequence;
  final List<int> payload;

  List<int> encode() {
    final bytes = <int>[
      ..._magic,
      version,
      type.value,
      sequence >> 8,
      sequence & 0xFF,
      payload.length >> 8,
      payload.length & 0xFF,
      ...payload,
    ];
    final crc = Crc.crc16Ccitt(bytes);
    return [...bytes, crc >> 8, crc & 0xFF];
  }

  static SoundFrame decode(List<int> bytes) {
    if (bytes.length < _headerLength + _trailerLength) {
      throw const FormatException('Frame is too short');
    }
    if (bytes[0] != _magic[0] || bytes[1] != _magic[1]) {
      throw const FormatException('Invalid frame marker');
    }
    final version = bytes[2];
    if (version != currentVersion) {
      throw FormatException('Unsupported protocol version: $version');
    }
    final type = FrameType.parse(bytes[3]);
    final sequence = (bytes[4] << 8) | bytes[5];
    final payloadLength = (bytes[6] << 8) | bytes[7];
    if (payloadLength > maxPayloadLength) {
      throw FormatException('Frame payload exceeds $maxPayloadLength bytes');
    }
    final expectedLength = _headerLength + payloadLength + _trailerLength;
    if (bytes.length != expectedLength) {
      throw FormatException(
        'Invalid frame length: expected $expectedLength, got ${bytes.length}',
      );
    }
    final payloadEnd = _headerLength + payloadLength;
    final expectedCrc = (bytes[payloadEnd] << 8) | bytes[payloadEnd + 1];
    final actualCrc = Crc.crc16Ccitt(bytes.sublist(0, payloadEnd));
    if (expectedCrc != actualCrc) {
      throw const FormatException('Frame CRC-16 mismatch');
    }
    return SoundFrame(
      version: version,
      type: type,
      sequence: sequence,
      payload: bytes.sublist(_headerLength, payloadEnd),
    );
  }
}
