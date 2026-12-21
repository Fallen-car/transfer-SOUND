import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'compression.dart';
import 'crc.dart';
import 'frame.dart';

const int maxTransferBytes = 100 * 1024;
const int maxTransferChunkSize = SoundFrame.maxPayloadLength - 8;
const int transferChunkSize = 1024;

enum TransferContentKind {
  text(0),
  file(1);

  const TransferContentKind(this.value);

  final int value;

  static TransferContentKind parse(int value) {
    for (final kind in values) {
      if (kind.value == value) return kind;
    }
    throw FormatException('Unknown transfer content kind: $value');
  }
}

enum TransferMode {
  safe(100),
  normal(1000),
  fast(3000);

  const TransferMode(this.nominalBitRate);

  final int nominalBitRate;
}

enum TransferStatus { completed, sentUnconfirmed, cancelled }

enum ReceiverStatus { idle, receiving, completed, cancelled, failed }

enum TransferNackReason {
  none(0),
  unsupportedVersion(1),
  invalidPayload(2),
  sessionMismatch(3),
  invalidMetadata(4),
  invalidSequence(5),
  conflictingDuplicate(6),
  incompleteTransfer(7),
  checksumMismatch(8),
  invalidState(9);

  const TransferNackReason(this.value);

  final int value;
}

class TransferMetadata {
  TransferMetadata({
    required this.kind,
    required this.name,
    required this.mimeType,
    required this.originalSize,
    required this.transmittedSize,
    required this.packetCount,
    required this.checksum,
    required this.chunkSize,
    required this.isCompressed,
  }) {
    _validate();
  }

  static const int _schemaVersion = 1;
  static const int _fixedLength = 23;
  static const int _maximumNameBytes = 1024;
  static const int _maximumMimeTypeBytes = 255;

  final TransferContentKind kind;
  final String name;
  final String mimeType;
  final int originalSize;
  final int transmittedSize;
  final int packetCount;
  final int checksum;
  final int chunkSize;
  final bool isCompressed;

  List<int> encode() {
    final nameBytes = utf8.encode(name);
    final mimeTypeBytes = utf8.encode(mimeType);
    final bytes = <int>[
      _schemaVersion,
      kind.value,
      isCompressed ? 1 : 0,
      chunkSize >> 8,
      chunkSize & 0xFF,
      ..._uint32Bytes(originalSize),
      ..._uint32Bytes(transmittedSize),
      packetCount >> 8,
      packetCount & 0xFF,
      ..._uint32Bytes(checksum),
      nameBytes.length >> 8,
      nameBytes.length & 0xFF,
      mimeTypeBytes.length >> 8,
      mimeTypeBytes.length & 0xFF,
      ...nameBytes,
      ...mimeTypeBytes,
    ];
    return bytes;
  }

  static TransferMetadata decode(List<int> bytes) {
    if (bytes.length < _fixedLength) {
      throw const FormatException('Transfer metadata is truncated');
    }
    if (bytes[0] != _schemaVersion) {
      throw FormatException('Unsupported metadata version: ${bytes[0]}');
    }
    if (bytes[2] > 1) {
      throw const FormatException('Invalid compression flag');
    }
    final nameLength = _readUint16(bytes, 19);
    final mimeTypeLength = _readUint16(bytes, 21);
    if (bytes.length != _fixedLength + nameLength + mimeTypeLength) {
      throw const FormatException('Transfer metadata length mismatch');
    }
    final nameStart = _fixedLength;
    final mimeTypeStart = nameStart + nameLength;
    try {
      return TransferMetadata(
        kind: TransferContentKind.parse(bytes[1]),
        name: utf8.decode(bytes.sublist(nameStart, mimeTypeStart)),
        mimeType: utf8.decode(bytes.sublist(mimeTypeStart)),
        chunkSize: _readUint16(bytes, 3),
        originalSize: _readUint32(bytes, 5),
        transmittedSize: _readUint32(bytes, 9),
        packetCount: _readUint16(bytes, 13),
        checksum: _readUint32(bytes, 15),
        isCompressed: bytes[2] == 1,
      );
    } on RangeError catch (error) {
      throw FormatException('Invalid transfer metadata: $error');
    }
  }

  void _validate() {
    if (originalSize < 0 || originalSize > maxTransferBytes) {
      throw RangeError.range(originalSize, 0, maxTransferBytes, 'originalSize');
    }
    if (transmittedSize < 0 || transmittedSize > maxTransferBytes) {
      throw RangeError.range(
        transmittedSize,
        0,
        maxTransferBytes,
        'transmittedSize',
      );
    }
    if (chunkSize < 1 || chunkSize > maxTransferChunkSize) {
      throw RangeError.range(chunkSize, 1, maxTransferChunkSize, 'chunkSize');
    }
    final expectedPackets = (transmittedSize + chunkSize - 1) ~/ chunkSize;
    if (packetCount != expectedPackets) {
      throw FormatException(
        'Packet count mismatch: expected $expectedPackets, got $packetCount',
      );
    }
    if (checksum < 0 || checksum > 0xFFFFFFFF) {
      throw RangeError.range(checksum, 0, 0xFFFFFFFF, 'checksum');
    }
    if (isCompressed && transmittedSize >= originalSize) {
      throw const FormatException('Compressed payload is not smaller');
    }
    if (!isCompressed && transmittedSize != originalSize) {
      throw const FormatException('Uncompressed payload size mismatch');
    }
    if (utf8.encode(name).length > _maximumNameBytes) {
      throw RangeError.range(
        utf8.encode(name).length,
        0,
        _maximumNameBytes,
        'name',
      );
    }
    if (utf8.encode(mimeType).length > _maximumMimeTypeBytes) {
      throw RangeError.range(
        utf8.encode(mimeType).length,
        0,
        _maximumMimeTypeBytes,
        'mimeType',
      );
    }
  }
}

class TransferReceipt {
  TransferReceipt({required this.metadata, required List<int> payload})
    : payload = List<int>.unmodifiable(payload);

  final TransferMetadata metadata;
  final List<int> payload;
}

class TransferProgress {
  const TransferProgress({
    required this.acknowledgedPackets,
    required this.totalPackets,
    required this.bytesTransferred,
    required this.totalBytes,
    required this.mode,
    required this.failedPackets,
    required this.resentPackets,
    required this.timeouts,
  });

  final int acknowledgedPackets;
  final int totalPackets;
  final int bytesTransferred;
  final int totalBytes;
  final TransferMode mode;
  final int failedPackets;
  final int resentPackets;
  final int timeouts;
}

class TransferResult {
  const TransferResult({
    required this.metadata,
    required this.status,
    required this.mode,
    required this.packetCount,
    required this.acknowledgedPackets,
    required this.resentPackets,
    required this.timeouts,
    required this.bytesTransferred,
    required this.checksumVerified,
    required this.compressed,
  });

  final TransferMetadata metadata;
  final TransferStatus status;
  final TransferMode mode;
  final int packetCount;
  final int acknowledgedPackets;
  final int resentPackets;
  final int timeouts;
  final int bytesTransferred;
  final bool checksumVerified;
  final bool compressed;
}

class TransferCancellation {
  bool _isCancelled = false;

  bool get isCancelled => _isCancelled;

  void cancel() {
    _isCancelled = true;
  }
}

class TransferException implements Exception {
  const TransferException(this.message);

  final String message;

  @override
  String toString() => 'TransferException: $message';
}

abstract interface class TransferLink {
  Future<void> setMode(TransferMode mode);

  Future<void> transmit(SoundFrame frame);

  Future<SoundFrame?> receiveResponse(Duration timeout);
}

class AdaptiveModeController {
  AdaptiveModeController(this.mode);

  static const int _failuresBeforeStepDown = 2;
  static const int _successesBeforeStepUp = 10;

  TransferMode mode;
  int _consecutiveFailures = 0;
  int _consecutiveSuccesses = 0;

  TransferMode recordPacketResult({required bool succeeded}) {
    if (succeeded) {
      _consecutiveFailures = 0;
      _consecutiveSuccesses++;
      if (_consecutiveSuccesses >= _successesBeforeStepUp) {
        final index = TransferMode.values.indexOf(mode);
        if (index < TransferMode.values.length - 1) {
          mode = TransferMode.values[index + 1];
        }
        _consecutiveSuccesses = 0;
      }
    } else {
      _consecutiveSuccesses = 0;
      _consecutiveFailures++;
      if (_consecutiveFailures >= _failuresBeforeStepDown) {
        final index = TransferMode.values.indexOf(mode);
        if (index > 0) mode = TransferMode.values[index - 1];
        _consecutiveFailures = 0;
      }
    }
    return mode;
  }
}

class ReliableTransferSender {
  const ReliableTransferSender();

  Future<TransferResult> send(
    List<int> payload, {
    required TransferLink link,
    TransferContentKind kind = TransferContentKind.file,
    String name = '',
    String mimeType = 'application/octet-stream',
    TransferMode initialMode = TransferMode.normal,
    int maxRetries = 3,
    int oneWayCopies = 3,
    bool allowOneWayFallback = true,
    Duration responseTimeout = const Duration(seconds: 1),
    TransferCancellation? cancellation,
    int? sessionId,
    void Function(TransferProgress progress)? onProgress,
  }) async {
    _validatePayload(payload);
    if (maxRetries < 0 || maxRetries > 10) {
      throw RangeError.range(maxRetries, 0, 10, 'maxRetries');
    }
    if (oneWayCopies < 1 || oneWayCopies > 10) {
      throw RangeError.range(oneWayCopies, 1, 10, 'oneWayCopies');
    }
    if (responseTimeout <= Duration.zero) {
      throw ArgumentError.value(responseTimeout, 'responseTimeout');
    }
    final session = sessionId ?? Random().nextInt(0x100000000);
    if (session < 0 || session > 0xFFFFFFFF) {
      throw RangeError.range(session, 0, 0xFFFFFFFF, 'sessionId');
    }

    final compression = PayloadCompression.compressIfSmaller(payload);
    final packetCount =
        (compression.bytes.length + transferChunkSize - 1) ~/ transferChunkSize;
    final metadata = TransferMetadata(
      kind: kind,
      name: name,
      mimeType: mimeType,
      originalSize: payload.length,
      transmittedSize: compression.bytes.length,
      packetCount: packetCount,
      checksum: Crc.crc32Ieee(payload),
      chunkSize: transferChunkSize,
      isCompressed: compression.isCompressed,
    );
    final controller = AdaptiveModeController(initialMode);
    final metrics = _TransferMetrics();
    await link.setMode(initialMode);

    if (cancellation?.isCancelled ?? false) {
      return _result(
        TransferStatus.cancelled,
        controller,
        metadata,
        metrics,
        checksumVerified: false,
        bytesTransferred: 0,
      );
    }

    final hello = SoundFrame(
      type: FrameType.hello,
      sequence: 0,
      payload: _uint32Bytes(session),
    );
    var handshakeComplete = false;
    for (var attempt = 0; attempt <= maxRetries; attempt++) {
      if (cancellation?.isCancelled ?? false) {
        return _cancel(link, session, controller, metadata, metrics);
      }
      if (attempt > 0) metrics.resentPackets++;
      await link.transmit(hello);
      metrics.framesSent++;
      final response = await _receive(link, responseTimeout);
      if (response == null) metrics.timeouts++;
      if (_isAcknowledgement(response, hello, session)) {
        handshakeComplete = true;
        break;
      }
    }

    if (!handshakeComplete) {
      if (!allowOneWayFallback) {
        throw const TransferException(
          'Receiver handshake failed and one-way mode is disabled',
        );
      }
      controller.mode = TransferMode.safe;
      await link.setMode(controller.mode);
      final endWasSent = await _sendOneWay(
        compression.bytes,
        metadata,
        session,
        link,
        oneWayCopies,
        cancellation,
        metrics,
        onProgress,
      );
      final wasCancelled = cancellation?.isCancelled ?? false;
      if (wasCancelled && !endWasSent) {
        return _cancel(link, session, controller, metadata, metrics);
      }
      return _result(
        TransferStatus.sentUnconfirmed,
        controller,
        metadata,
        metrics,
        checksumVerified: false,
        bytesTransferred: endWasSent ? payload.length : 0,
      );
    }

    final metadataFrame = SoundFrame(
      type: FrameType.metadata,
      sequence: 0,
      payload: [..._uint32Bytes(session), ...metadata.encode()],
    );
    var acknowledged = await _sendWithAcknowledgement(
      metadataFrame,
      session,
      link,
      controller,
      metrics,
      maxRetries,
      responseTimeout,
      isDataPacket: false,
    );
    if (!acknowledged) {
      throw const TransferException('Receiver rejected transfer metadata');
    }

    for (var sequence = 0; sequence < metadata.packetCount; sequence++) {
      if (cancellation?.isCancelled ?? false) {
        return _cancel(link, session, controller, metadata, metrics);
      }
      final offset = sequence * metadata.chunkSize;
      final end = min(offset + metadata.chunkSize, compression.bytes.length);
      final dataFrame = SoundFrame(
        type: FrameType.data,
        sequence: sequence,
        payload: [
          ..._uint32Bytes(session),
          ..._uint32Bytes(offset),
          ...compression.bytes.sublist(offset, end),
        ],
      );
      acknowledged = await _sendWithAcknowledgement(
        dataFrame,
        session,
        link,
        controller,
        metrics,
        maxRetries,
        responseTimeout,
        isDataPacket: true,
      );
      if (!acknowledged) {
        throw TransferException('Packet $sequence was not acknowledged');
      }
      onProgress?.call(
        TransferProgress(
          acknowledgedPackets: metrics.acknowledgedPackets,
          totalPackets: metadata.packetCount,
          bytesTransferred: min(
            payload.length,
            ((sequence + 1) * payload.length / max(metadata.packetCount, 1))
                .ceil(),
          ),
          totalBytes: payload.length,
          mode: controller.mode,
          failedPackets: metrics.failedPackets,
          resentPackets: metrics.resentPackets,
          timeouts: metrics.timeouts,
        ),
      );
    }

    if (cancellation?.isCancelled ?? false) {
      return _cancel(link, session, controller, metadata, metrics);
    }
    final endFrame = SoundFrame(
      type: FrameType.end,
      sequence: metadata.packetCount,
      payload: [..._uint32Bytes(session), ..._uint32Bytes(metadata.checksum)],
    );
    acknowledged = await _sendWithAcknowledgement(
      endFrame,
      session,
      link,
      controller,
      metrics,
      maxRetries,
      responseTimeout,
      isDataPacket: false,
    );
    if (!acknowledged) {
      throw const TransferException(
        'Receiver did not verify the final transfer checksum',
      );
    }
    return _result(
      TransferStatus.completed,
      controller,
      metadata,
      metrics,
      checksumVerified: true,
      bytesTransferred: payload.length,
    );
  }

  Future<bool> _sendOneWay(
    List<int> bytes,
    TransferMetadata metadata,
    int session,
    TransferLink link,
    int copies,
    TransferCancellation? cancellation,
    _TransferMetrics metrics,
    void Function(TransferProgress progress)? onProgress,
  ) async {
    var endWasSent = false;
    final frames = <SoundFrame>[
      SoundFrame(
        type: FrameType.metadata,
        sequence: 0,
        payload: [..._uint32Bytes(session), ...metadata.encode()],
      ),
      for (var sequence = 0; sequence < metadata.packetCount; sequence++)
        _dataFrame(bytes, metadata, session, sequence),
      SoundFrame(
        type: FrameType.end,
        sequence: metadata.packetCount,
        payload: [..._uint32Bytes(session), ..._uint32Bytes(metadata.checksum)],
      ),
    ];
    for (var copy = 0; copy < copies; copy++) {
      for (final frame in frames) {
        if (cancellation?.isCancelled ?? false) return endWasSent;
        await link.transmit(frame);
        metrics.framesSent++;
        if (frame.type == FrameType.end) endWasSent = true;
        if (frame.type == FrameType.data && copy == 0) {
          final acknowledged = min(frame.sequence + 1, metadata.packetCount);
          onProgress?.call(
            TransferProgress(
              acknowledgedPackets: acknowledged,
              totalPackets: metadata.packetCount,
              bytesTransferred: min(
                metadata.originalSize,
                (acknowledged *
                        metadata.originalSize /
                        max(metadata.packetCount, 1))
                    .ceil(),
              ),
              totalBytes: metadata.originalSize,
              mode: TransferMode.safe,
              failedPackets: metrics.failedPackets,
              resentPackets: metrics.resentPackets,
              timeouts: metrics.timeouts,
            ),
          );
        }
      }
    }
    return endWasSent;
  }

  SoundFrame _dataFrame(
    List<int> bytes,
    TransferMetadata metadata,
    int session,
    int sequence,
  ) {
    final offset = sequence * metadata.chunkSize;
    final end = min(offset + metadata.chunkSize, bytes.length);
    return SoundFrame(
      type: FrameType.data,
      sequence: sequence,
      payload: [
        ..._uint32Bytes(session),
        ..._uint32Bytes(offset),
        ...bytes.sublist(offset, end),
      ],
    );
  }

  Future<bool> _sendWithAcknowledgement(
    SoundFrame frame,
    int session,
    TransferLink link,
    AdaptiveModeController controller,
    _TransferMetrics metrics,
    int maxRetries,
    Duration responseTimeout, {
    required bool isDataPacket,
  }) async {
    for (var attempt = 0; attempt <= maxRetries; attempt++) {
      if (attempt > 0) {
        metrics.resentPackets++;
        final previousMode = controller.mode;
        controller.recordPacketResult(succeeded: false);
        if (controller.mode != previousMode) {
          await link.setMode(controller.mode);
        }
      }
      await link.transmit(frame);
      metrics.framesSent++;
      final response = await _receive(link, responseTimeout);
      if (response == null) metrics.timeouts++;
      if (_isAcknowledgement(response, frame, session)) {
        if (isDataPacket) {
          metrics.acknowledgedPackets++;
          final previousMode = controller.mode;
          controller.recordPacketResult(succeeded: true);
          if (controller.mode != previousMode) {
            await link.setMode(controller.mode);
          }
        }
        return true;
      }
      if (isDataPacket) metrics.failedPackets++;
    }
    return false;
  }

  Future<TransferResult> _cancel(
    TransferLink link,
    int session,
    AdaptiveModeController controller,
    TransferMetadata metadata,
    _TransferMetrics metrics,
  ) async {
    await link.transmit(
      SoundFrame(
        type: FrameType.cancel,
        sequence: 0,
        payload: _uint32Bytes(session),
      ),
    );
    metrics.framesSent++;
    return _result(
      TransferStatus.cancelled,
      controller,
      metadata,
      metrics,
      checksumVerified: false,
      bytesTransferred: 0,
    );
  }

  TransferResult _result(
    TransferStatus status,
    AdaptiveModeController controller,
    TransferMetadata metadata,
    _TransferMetrics metrics, {
    required bool checksumVerified,
    required int bytesTransferred,
  }) {
    return TransferResult(
      metadata: metadata,
      status: status,
      mode: controller.mode,
      packetCount: metadata.packetCount,
      acknowledgedPackets: metrics.acknowledgedPackets,
      resentPackets: metrics.resentPackets,
      timeouts: metrics.timeouts,
      bytesTransferred: bytesTransferred,
      checksumVerified: checksumVerified,
      compressed: metadata.isCompressed,
    );
  }

  Future<SoundFrame?> _receive(TransferLink link, Duration timeout) async {
    try {
      return await link.receiveResponse(timeout).timeout(timeout);
    } on TimeoutException {
      return null;
    }
  }

  bool _isAcknowledgement(
    SoundFrame? response,
    SoundFrame original,
    int session,
  ) {
    if (response == null ||
        response.version != SoundFrame.currentVersion ||
        (response.type != FrameType.acknowledgement &&
            response.type != FrameType.negativeAcknowledgement) ||
        response.payload.length != 8) {
      return false;
    }
    final payload = response.payload;
    final matches =
        _readUint32(payload, 0) == session &&
        payload[4] == original.type.value &&
        _readUint16(payload, 5) == original.sequence;
    return matches && response.type == FrameType.acknowledgement;
  }

  void _validatePayload(List<int> payload) {
    if (payload.length > maxTransferBytes) {
      throw RangeError.range(payload.length, 0, maxTransferBytes, 'payload');
    }
    for (final byte in payload) {
      if (byte < 0 || byte > 0xFF) {
        throw RangeError.range(byte, 0, 0xFF, 'payload byte');
      }
    }
  }
}

class TransferReceiver {
  ReceiverStatus _status = ReceiverStatus.idle;
  int? _sessionId;
  TransferMetadata? _metadata;
  List<int>? _transmittedPayload;
  List<bool>? _receivedPackets;
  int _resentPackets = 0;
  TransferReceipt? receipt;

  ReceiverStatus get status => _status;
  TransferMetadata? get metadata => _metadata;
  int get resentPackets => _resentPackets;

  int get receivedPacketCount =>
      _receivedPackets?.where((received) => received).length ?? 0;

  SoundFrame handleFrame(SoundFrame frame) {
    if (frame.version != SoundFrame.currentVersion) {
      return _reply(
        frame,
        FrameType.negativeAcknowledgement,
        TransferNackReason.unsupportedVersion,
        _sessionIn(frame) ?? 0,
      );
    }
    switch (frame.type) {
      case FrameType.hello:
        return _handleHello(frame);
      case FrameType.metadata:
        return _handleMetadata(frame);
      case FrameType.data:
        return _handleData(frame);
      case FrameType.end:
        return _handleEnd(frame);
      case FrameType.cancel:
        return _handleCancel(frame);
      case FrameType.acknowledgement:
      case FrameType.negativeAcknowledgement:
        return _reply(
          frame,
          FrameType.negativeAcknowledgement,
          TransferNackReason.invalidState,
          _sessionIn(frame) ?? 0,
        );
    }
  }

  SoundFrame _handleHello(SoundFrame frame) {
    if (frame.payload.length != 4) {
      return _reply(
        frame,
        FrameType.negativeAcknowledgement,
        TransferNackReason.invalidPayload,
        _sessionIn(frame) ?? 0,
      );
    }
    final session = _readUint32(frame.payload, 0);
    if (_status == ReceiverStatus.receiving && session != _sessionId) {
      return _reply(
        frame,
        FrameType.negativeAcknowledgement,
        TransferNackReason.invalidState,
        session,
      );
    }
    if (session != _sessionId || _status == ReceiverStatus.idle) {
      _sessionId = session;
      _metadata = null;
      _transmittedPayload = null;
      _receivedPackets = null;
      _resentPackets = 0;
      receipt = null;
      _status = ReceiverStatus.idle;
    }
    return _reply(
      frame,
      FrameType.acknowledgement,
      TransferNackReason.none,
      session,
    );
  }

  SoundFrame _handleMetadata(SoundFrame frame) {
    final session = _sessionIn(frame);
    if (session == null || session != _sessionId) {
      return _reply(
        frame,
        FrameType.negativeAcknowledgement,
        TransferNackReason.sessionMismatch,
        session ?? 0,
      );
    }
    if (frame.payload.length < 4) {
      return _reply(
        frame,
        FrameType.negativeAcknowledgement,
        TransferNackReason.invalidPayload,
        session,
      );
    }
    if (_status == ReceiverStatus.cancelled ||
        _status == ReceiverStatus.failed) {
      return _reply(
        frame,
        FrameType.negativeAcknowledgement,
        TransferNackReason.invalidState,
        session,
      );
    }
    try {
      final incoming = TransferMetadata.decode(frame.payload.sublist(4));
      if (_metadata != null && !_sameMetadata(_metadata!, incoming)) {
        return _reply(
          frame,
          FrameType.negativeAcknowledgement,
          TransferNackReason.invalidMetadata,
          session,
        );
      }
      if (_metadata == null) {
        _metadata = incoming;
        _transmittedPayload = List<int>.filled(incoming.transmittedSize, 0);
        _receivedPackets = List<bool>.filled(incoming.packetCount, false);
      }
      if (_status != ReceiverStatus.completed) {
        _status = ReceiverStatus.receiving;
      }
      return _reply(
        frame,
        FrameType.acknowledgement,
        TransferNackReason.none,
        session,
      );
    } on FormatException {
      return _reply(
        frame,
        FrameType.negativeAcknowledgement,
        TransferNackReason.invalidMetadata,
        session,
      );
    }
  }

  SoundFrame _handleData(SoundFrame frame) {
    final session = _sessionIn(frame);
    final metadata = _metadata;
    final data = _transmittedPayload;
    final received = _receivedPackets;
    if (session == null || session != _sessionId) {
      return _reply(
        frame,
        FrameType.negativeAcknowledgement,
        TransferNackReason.sessionMismatch,
        session ?? 0,
      );
    }
    if (metadata == null ||
        data == null ||
        received == null ||
        (_status != ReceiverStatus.receiving &&
            _status != ReceiverStatus.completed)) {
      return _reply(
        frame,
        FrameType.negativeAcknowledgement,
        TransferNackReason.invalidState,
        session,
      );
    }
    if (frame.payload.length < 8 ||
        frame.sequence < 0 ||
        frame.sequence >= metadata.packetCount) {
      return _reply(
        frame,
        FrameType.negativeAcknowledgement,
        TransferNackReason.invalidSequence,
        session,
      );
    }
    final offset = _readUint32(frame.payload, 4);
    final expectedOffset = frame.sequence * metadata.chunkSize;
    final expectedLength = min(
      metadata.chunkSize,
      metadata.transmittedSize - expectedOffset,
    );
    final chunk = frame.payload.sublist(8);
    if (offset != expectedOffset || chunk.length != expectedLength) {
      return _reply(
        frame,
        FrameType.negativeAcknowledgement,
        TransferNackReason.invalidSequence,
        session,
      );
    }
    if (received[frame.sequence]) {
      final identical = List<int>.generate(
        chunk.length,
        (index) => data[offset + index] == chunk[index] ? 1 : 0,
      ).every((same) => same == 1);
      if (identical) _resentPackets++;
      return _reply(
        frame,
        identical
            ? FrameType.acknowledgement
            : FrameType.negativeAcknowledgement,
        identical
            ? TransferNackReason.none
            : TransferNackReason.conflictingDuplicate,
        session,
      );
    }
    data.setRange(offset, offset + chunk.length, chunk);
    received[frame.sequence] = true;
    return _reply(
      frame,
      FrameType.acknowledgement,
      TransferNackReason.none,
      session,
    );
  }

  SoundFrame _handleEnd(SoundFrame frame) {
    final session = _sessionIn(frame);
    final metadata = _metadata;
    final data = _transmittedPayload;
    final received = _receivedPackets;
    if (session == null || session != _sessionId) {
      return _reply(
        frame,
        FrameType.negativeAcknowledgement,
        TransferNackReason.sessionMismatch,
        session ?? 0,
      );
    }
    if (frame.payload.length != 8 || metadata == null || data == null) {
      return _reply(
        frame,
        FrameType.negativeAcknowledgement,
        TransferNackReason.invalidState,
        session,
      );
    }
    if (_readUint32(frame.payload, 4) != metadata.checksum) {
      _status = ReceiverStatus.failed;
      return _reply(
        frame,
        FrameType.negativeAcknowledgement,
        TransferNackReason.checksumMismatch,
        session,
      );
    }
    if (_status == ReceiverStatus.completed && receipt != null) {
      return _reply(
        frame,
        FrameType.acknowledgement,
        TransferNackReason.none,
        session,
      );
    }
    if (_status != ReceiverStatus.receiving ||
        received == null ||
        received.any((receivedPacket) => !receivedPacket)) {
      return _reply(
        frame,
        FrameType.negativeAcknowledgement,
        TransferNackReason.incompleteTransfer,
        session,
      );
    }
    List<int> payload;
    try {
      payload = PayloadCompression.decompress(
        CompressionResult(
          bytes: data,
          originalLength: metadata.originalSize,
          isCompressed: metadata.isCompressed,
        ),
        maxOutputLength: maxTransferBytes,
      );
    } on FormatException {
      _status = ReceiverStatus.failed;
      return _reply(
        frame,
        FrameType.negativeAcknowledgement,
        TransferNackReason.checksumMismatch,
        session,
      );
    }
    if (Crc.crc32Ieee(payload) != metadata.checksum) {
      _status = ReceiverStatus.failed;
      return _reply(
        frame,
        FrameType.negativeAcknowledgement,
        TransferNackReason.checksumMismatch,
        session,
      );
    }
    receipt = TransferReceipt(metadata: metadata, payload: payload);
    _status = ReceiverStatus.completed;
    return _reply(
      frame,
      FrameType.acknowledgement,
      TransferNackReason.none,
      session,
    );
  }

  SoundFrame _handleCancel(SoundFrame frame) {
    final session = _sessionIn(frame);
    if (frame.payload.length != 4 || session == null || session != _sessionId) {
      return _reply(
        frame,
        FrameType.negativeAcknowledgement,
        TransferNackReason.sessionMismatch,
        session ?? 0,
      );
    }
    if (_status == ReceiverStatus.receiving) {
      _status = ReceiverStatus.cancelled;
      _metadata = null;
      _transmittedPayload = null;
      _receivedPackets = null;
    }
    return _reply(
      frame,
      FrameType.acknowledgement,
      TransferNackReason.none,
      session,
    );
  }

  int? _sessionIn(SoundFrame frame) =>
      frame.payload.length < 4 ? null : _readUint32(frame.payload, 0);

  SoundFrame _reply(
    SoundFrame request,
    FrameType type,
    TransferNackReason reason,
    int session,
  ) {
    return SoundFrame(
      type: type,
      sequence: request.sequence,
      payload: [
        ..._uint32Bytes(session),
        request.type.value,
        request.sequence >> 8,
        request.sequence & 0xFF,
        reason.value,
      ],
    );
  }

  bool _sameMetadata(TransferMetadata first, TransferMetadata second) =>
      first.kind == second.kind &&
      first.name == second.name &&
      first.mimeType == second.mimeType &&
      first.originalSize == second.originalSize &&
      first.transmittedSize == second.transmittedSize &&
      first.packetCount == second.packetCount &&
      first.checksum == second.checksum &&
      first.chunkSize == second.chunkSize &&
      first.isCompressed == second.isCompressed;
}

class _TransferMetrics {
  int framesSent = 0;
  int failedPackets = 0;
  int resentPackets = 0;
  int timeouts = 0;
  int acknowledgedPackets = 0;
}

List<int> _uint32Bytes(int value) => [
  (value >> 24) & 0xFF,
  (value >> 16) & 0xFF,
  (value >> 8) & 0xFF,
  value & 0xFF,
];

int _readUint16(List<int> bytes, int offset) =>
    (bytes[offset] << 8) | bytes[offset + 1];

int _readUint32(List<int> bytes, int offset) =>
    (bytes[offset] << 24) |
    (bytes[offset + 1] << 16) |
    (bytes[offset + 2] << 8) |
    bytes[offset + 3];
