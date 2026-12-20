abstract final class Crc {
  static const int _crc16Polynomial = 0x1021;
  static const int _crc32Polynomial = 0xEDB88320;
  static const int _uint16Mask = 0xFFFF;
  static const int _uint32Mask = 0xFFFFFFFF;

  static int crc16Ccitt(List<int> bytes) {
    var crc = _uint16Mask;
    for (final byte in bytes) {
      _validateByte(byte);
      crc ^= byte << 8;
      for (var bit = 0; bit < 8; bit++) {
        crc = (crc & 0x8000) != 0
            ? ((crc << 1) ^ _crc16Polynomial) & _uint16Mask
            : (crc << 1) & _uint16Mask;
      }
    }
    return crc;
  }

  static int crc32Ieee(List<int> bytes) {
    var crc = _uint32Mask;
    for (final byte in bytes) {
      _validateByte(byte);
      crc ^= byte;
      for (var bit = 0; bit < 8; bit++) {
        crc = (crc & 1) != 0 ? (crc >> 1) ^ _crc32Polynomial : crc >> 1;
      }
    }
    return (crc ^ _uint32Mask) & _uint32Mask;
  }

  static void _validateByte(int byte) {
    if (byte < 0 || byte > 0xFF) {
      throw RangeError.range(byte, 0, 0xFF, 'byte');
    }
  }
}
