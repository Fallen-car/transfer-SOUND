import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:sound_modem/protocol/transfer.dart';

enum TransferDirection { sent, received }

class TransferHistoryEntry {
  TransferHistoryEntry({
    required this.id,
    required this.name,
    required this.kind,
    required this.direction,
    required this.mode,
    required this.status,
    required this.checksumVerified,
    required this.byteLength,
    required this.packetCount,
    required this.resentPackets,
    required this.finishedAt,
  }) {
    if (id.isEmpty) throw ArgumentError.value(id, 'id');
    if (byteLength < 0 || byteLength > maxTransferBytes) {
      throw RangeError.range(byteLength, 0, maxTransferBytes, 'byteLength');
    }
    if (packetCount < 0) {
      throw RangeError.value(packetCount, 'packetCount');
    }
    if (resentPackets < 0) {
      throw RangeError.value(resentPackets, 'resentPackets');
    }
    if ((status == TransferStatus.completed) != checksumVerified) {
      throw ArgumentError(
        'Completed history entries require a verified checksum; '
        'other statuses must remain unverified.',
      );
    }
  }

  static const int _schemaVersion = 1;

  final String id;
  final String name;
  final TransferContentKind kind;
  final TransferDirection direction;
  final TransferMode mode;
  final TransferStatus status;
  final bool checksumVerified;
  final int byteLength;
  final int packetCount;
  final int resentPackets;
  final DateTime finishedAt;

  factory TransferHistoryEntry.fromResult({
    required TransferMetadata metadata,
    required TransferResult result,
    required TransferDirection direction,
    DateTime? finishedAt,
  }) {
    final time = finishedAt ?? DateTime.now().toUtc();
    return TransferHistoryEntry(
      id: time.microsecondsSinceEpoch.toString(),
      name: metadata.kind == TransferContentKind.file ? metadata.name : '',
      kind: metadata.kind,
      direction: direction,
      mode: result.mode,
      status: result.status,
      checksumVerified: result.checksumVerified,
      byteLength: metadata.originalSize,
      packetCount: result.packetCount,
      resentPackets: result.resentPackets,
      finishedAt: time,
    );
  }

  Map<String, Object> toJson() => {
    'schemaVersion': _schemaVersion,
    'id': id,
    'name': name,
    'kind': kind.name,
    'direction': direction.name,
    'mode': mode.name,
    'status': status.name,
    'checksumVerified': checksumVerified,
    'byteLength': byteLength,
    'packetCount': packetCount,
    'resentPackets': resentPackets,
    'finishedAt': finishedAt.toIso8601String(),
  };

  factory TransferHistoryEntry.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['schemaVersion'] != _schemaVersion) {
      throw const FormatException('Unsupported transfer history record');
    }
    try {
      return TransferHistoryEntry(
        id: _stringField(value, 'id'),
        name: _stringField(value, 'name'),
        kind: _enumField(TransferContentKind.values, value['kind'], 'kind'),
        direction: _enumField(
          TransferDirection.values,
          value['direction'],
          'direction',
        ),
        mode: _enumField(TransferMode.values, value['mode'], 'mode'),
        status: _enumField(TransferStatus.values, value['status'], 'status'),
        checksumVerified: _boolField(value, 'checksumVerified'),
        byteLength: _intField(value, 'byteLength'),
        packetCount: _intField(value, 'packetCount'),
        resentPackets: _intField(value, 'resentPackets'),
        finishedAt: DateTime.parse(_stringField(value, 'finishedAt')),
      );
    } on ArgumentError catch (error) {
      throw FormatException('Invalid transfer history record: $error');
    } on FormatException catch (error) {
      throw FormatException('Invalid transfer history record: $error');
    }
  }
}

class TransferHistoryStore {
  TransferHistoryStore({required File file}) : _file = file;

  final File _file;
  Future<void> _writeQueue = Future<void>.value();

  static Future<TransferHistoryStore> openLocal() async {
    final directory = await getApplicationSupportDirectory();
    return TransferHistoryStore(
      file: File(
        '${directory.path}${Platform.pathSeparator}transfer_history.jsonl',
      ),
    );
  }

  Future<List<TransferHistoryEntry>> load() async {
    await _writeQueue;
    if (!await _file.exists()) return const [];
    final lines = const LineSplitter().convert(await _file.readAsString());
    final entries = <TransferHistoryEntry>[];
    for (var index = 0; index < lines.length; index++) {
      if (lines[index].isEmpty) continue;
      try {
        entries.add(TransferHistoryEntry.fromJson(jsonDecode(lines[index])));
      } on FormatException catch (error) {
        throw FormatException(
          'Transfer history line ${index + 1} is invalid: $error',
        );
      }
    }
    entries.sort(
      (first, second) => second.finishedAt.compareTo(first.finishedAt),
    );
    return List<TransferHistoryEntry>.unmodifiable(entries);
  }

  Future<void> record(TransferHistoryEntry entry) {
    final completer = Completer<void>();
    _writeQueue = _writeQueue.then((_) async {
      try {
        await _file.parent.create(recursive: true);
        await _file.writeAsString(
          '${jsonEncode(entry.toJson())}\n',
          mode: FileMode.append,
          flush: true,
        );
        completer.complete();
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }
}

String _stringField(Map<String, dynamic> value, String field) {
  final result = value[field];
  if (result is! String) throw FormatException('Invalid "$field" field');
  return result;
}

int _intField(Map<String, dynamic> value, String field) {
  final result = value[field];
  if (result is! int) throw FormatException('Invalid "$field" field');
  return result;
}

bool _boolField(Map<String, dynamic> value, String field) {
  final result = value[field];
  if (result is! bool) throw FormatException('Invalid "$field" field');
  return result;
}

T _enumField<T extends Enum>(List<T> values, Object? value, String field) {
  if (value is! String) throw FormatException('Invalid "$field" field');
  for (final item in values) {
    if (item.name == value) return item;
  }
  throw FormatException('Unknown "$field" value: $value');
}
