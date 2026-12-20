class ReedSolomonCodec {
  const ReedSolomonCodec();

  static const int dataSymbols = 223;
  static const int paritySymbols = 32;
  static const int codewordSymbols = dataSymbols + paritySymbols;
  static const int maxCorrectableSymbols = paritySymbols ~/ 2;

  static final _GaloisField _field = _GaloisField();
  static final List<int> _generator = _createGenerator();

  List<int> encode(List<int> data) {
    _validateBytes(data);
    final encoded = <int>[];
    for (var offset = 0; offset < data.length; offset += dataSymbols) {
      final end = (offset + dataSymbols).clamp(0, data.length);
      final block = List<int>.filled(dataSymbols, 0)
        ..setRange(0, end - offset, data, offset);
      encoded.addAll(_encodeBlock(block));
    }
    return encoded;
  }

  List<int> decode(List<int> encoded, {required int originalLength}) {
    return List<int>.of(
      decodeDetailed(encoded, originalLength: originalLength).bytes,
    );
  }

  ReedSolomonDecodeResult decodeDetailed(
    List<int> encoded, {
    required int originalLength,
  }) {
    if (originalLength < 0) {
      throw RangeError.value(originalLength, 'originalLength');
    }
    _validateBytes(encoded);
    final blockCount = (originalLength + dataSymbols - 1) ~/ dataSymbols;
    final expectedLength = blockCount * codewordSymbols;
    if (encoded.length != expectedLength) {
      throw FormatException(
        'Encoded length mismatch: expected $expectedLength, '
        'got ${encoded.length}',
      );
    }
    final decoded = <int>[];
    var correctedSymbols = 0;
    var correctedBits = 0;
    var remaining = originalLength;
    for (var offset = 0; offset < encoded.length; offset += codewordSymbols) {
      final block = encoded.sublist(offset, offset + codewordSymbols);
      final result = _decodeBlock(block);
      final blockLength = remaining.clamp(0, dataSymbols);
      decoded.addAll(result.data.take(blockLength));
      correctedSymbols += result.correctedSymbols;
      correctedBits += result.correctedBits;
      remaining -= blockLength;
    }
    return ReedSolomonDecodeResult(
      bytes: decoded,
      correctedSymbols: correctedSymbols,
      correctedBits: correctedBits,
    );
  }

  List<int> _encodeBlock(List<int> data) {
    final remainder = List<int>.filled(paritySymbols, 0);
    for (final byte in data) {
      final factor = byte ^ remainder.first;
      for (var index = 0; index < paritySymbols; index++) {
        final next = index + 1 < paritySymbols ? remainder[index + 1] : 0;
        remainder[index] =
            next ^ _field.multiply(_generator[index + 1], factor);
      }
    }
    return [...data, ...remainder];
  }

  _DecodedCodeword _decodeBlock(List<int> codeword) {
    final syndromes = _calculateSyndromes(codeword);
    if (syndromes.every((syndrome) => syndrome == 0)) {
      return _DecodedCodeword(
        data: codeword.take(dataSymbols).toList(),
        correctedSymbols: 0,
        correctedBits: 0,
      );
    }

    final locator = _findErrorLocator(syndromes);
    final errorCount = locator.length - 1;
    if (errorCount == 0 || errorCount > maxCorrectableSymbols) {
      throw const FormatException('Too many Reed-Solomon symbol errors');
    }

    final positions = <int>[];
    final locations = <int>[];
    for (var position = 0; position < codewordSymbols; position++) {
      final exponent = codewordSymbols - 1 - position;
      final location = _field.exp(exponent);
      final inverse = _field.divide(1, location);
      if (_evaluateAscending(locator, inverse) == 0) {
        positions.add(position);
        locations.add(location);
      }
    }
    if (positions.length != errorCount) {
      throw const FormatException('Reed-Solomon error locations are invalid');
    }

    final magnitudes = _solveErrorMagnitudes(syndromes, locations);
    var correctedBits = 0;
    for (var index = 0; index < positions.length; index++) {
      correctedBits += _populationCount(magnitudes[index]);
      codeword[positions[index]] ^= magnitudes[index];
    }
    if (_calculateSyndromes(codeword).any((syndrome) => syndrome != 0)) {
      throw const FormatException('Reed-Solomon correction failed');
    }
    return _DecodedCodeword(
      data: codeword.take(dataSymbols).toList(),
      correctedSymbols: positions.length,
      correctedBits: correctedBits,
    );
  }

  static int _populationCount(int value) {
    var count = 0;
    while (value > 0) {
      count += value & 1;
      value >>= 1;
    }
    return count;
  }

  static List<int> _calculateSyndromes(List<int> codeword) {
    return [
      for (var root = 1; root <= paritySymbols; root++)
        _evaluateDescending(codeword, _field.exp(root)),
    ];
  }

  static List<int> _findErrorLocator(List<int> syndromes) {
    final current = List<int>.filled(paritySymbols + 1, 0);
    final previous = List<int>.filled(paritySymbols + 1, 0);
    current[0] = 1;
    previous[0] = 1;
    var degree = 0;
    var shift = 1;
    var lastDiscrepancy = 1;

    for (var index = 0; index < syndromes.length; index++) {
      var discrepancy = syndromes[index];
      for (var coefficient = 1; coefficient <= degree; coefficient++) {
        discrepancy ^= _field.multiply(
          current[coefficient],
          syndromes[index - coefficient],
        );
      }
      if (discrepancy == 0) {
        shift++;
        continue;
      }

      final saved = List<int>.of(current);
      final scale = _field.divide(discrepancy, lastDiscrepancy);
      for (
        var coefficient = 0;
        coefficient + shift < current.length;
        coefficient++
      ) {
        if (previous[coefficient] != 0) {
          current[coefficient + shift] ^= _field.multiply(
            scale,
            previous[coefficient],
          );
        }
      }
      if (2 * degree <= index) {
        degree = index + 1 - degree;
        for (
          var coefficient = 0;
          coefficient < previous.length;
          coefficient++
        ) {
          previous[coefficient] = saved[coefficient];
        }
        lastDiscrepancy = discrepancy;
        shift = 1;
      } else {
        shift++;
      }
    }
    if (degree > maxCorrectableSymbols) {
      throw const FormatException('Too many Reed-Solomon symbol errors');
    }
    return current.take(degree + 1).toList();
  }

  static List<int> _solveErrorMagnitudes(
    List<int> syndromes,
    List<int> locations,
  ) {
    final count = locations.length;
    final matrix = <List<int>>[
      for (var row = 0; row < count; row++)
        [
          for (final location in locations) _field.power(location, row + 1),
          syndromes[row],
        ],
    ];

    for (var column = 0; column < count; column++) {
      var pivot = column;
      while (pivot < count && matrix[pivot][column] == 0) {
        pivot++;
      }
      if (pivot == count) {
        throw const FormatException('Reed-Solomon magnitudes are singular');
      }
      if (pivot != column) {
        final row = matrix[column];
        matrix[column] = matrix[pivot];
        matrix[pivot] = row;
      }

      final pivotRow = matrix[column];
      final inverse = _field.divide(1, pivotRow[column]);
      for (var entry = column; entry <= count; entry++) {
        pivotRow[entry] = _field.multiply(pivotRow[entry], inverse);
      }
      for (var row = 0; row < count; row++) {
        if (row == column) continue;
        final factor = matrix[row][column];
        for (var entry = column; entry <= count; entry++) {
          matrix[row][entry] ^= _field.multiply(factor, pivotRow[entry]);
        }
      }
    }
    return [for (var index = 0; index < count; index++) matrix[index][count]];
  }

  static int _evaluateDescending(List<int> polynomial, int value) {
    var result = 0;
    for (final coefficient in polynomial) {
      result = _field.multiply(result, value) ^ coefficient;
    }
    return result;
  }

  static int _evaluateAscending(List<int> polynomial, int value) {
    var result = 0;
    for (var index = polynomial.length - 1; index >= 0; index--) {
      result = _field.multiply(result, value) ^ polynomial[index];
    }
    return result;
  }

  static List<int> _createGenerator() {
    var polynomial = <int>[1];
    for (var root = 1; root <= paritySymbols; root++) {
      final next = List<int>.filled(polynomial.length + 1, 0);
      final rootValue = _field.exp(root);
      for (var index = 0; index < polynomial.length; index++) {
        next[index] ^= polynomial[index];
        next[index + 1] ^= _field.multiply(polynomial[index], rootValue);
      }
      polynomial = next;
    }
    return List<int>.unmodifiable(polynomial);
  }

  static void _validateBytes(List<int> bytes) {
    for (final byte in bytes) {
      if (byte < 0 || byte > 0xFF) {
        throw RangeError.range(byte, 0, 0xFF, 'byte');
      }
    }
  }
}

class ReedSolomonDecodeResult {
  ReedSolomonDecodeResult({
    required List<int> bytes,
    required this.correctedSymbols,
    required this.correctedBits,
  }) : bytes = List<int>.unmodifiable(bytes);

  final List<int> bytes;
  final int correctedSymbols;
  final int correctedBits;
}

class _DecodedCodeword {
  const _DecodedCodeword({
    required this.data,
    required this.correctedSymbols,
    required this.correctedBits,
  });

  final List<int> data;
  final int correctedSymbols;
  final int correctedBits;
}

class _GaloisField {
  _GaloisField() {
    var value = 1;
    for (var index = 0; index < 255; index++) {
      _exponents[index] = value;
      _logarithms[value] = index;
      value <<= 1;
      if ((value & 0x100) != 0) value ^= 0x11D;
    }
    for (var index = 255; index < _exponents.length; index++) {
      _exponents[index] = _exponents[index - 255];
    }
  }

  final List<int> _exponents = List<int>.filled(512, 0);
  final List<int> _logarithms = List<int>.filled(256, -1);

  int exp(int exponent) => _exponents[exponent % 255];

  int multiply(int left, int right) {
    if (left == 0 || right == 0) return 0;
    return _exponents[_logarithms[left] + _logarithms[right]];
  }

  int divide(int numerator, int denominator) {
    if (denominator == 0) {
      throw const FormatException('Division by zero in Reed-Solomon field');
    }
    if (numerator == 0) return 0;
    final exponent = (_logarithms[numerator] - _logarithms[denominator]) % 255;
    return _exponents[exponent];
  }

  int power(int value, int exponent) {
    if (exponent == 0) return 1;
    if (value == 0) return 0;
    return _exponents[(_logarithms[value] * exponent) % 255];
  }
}
