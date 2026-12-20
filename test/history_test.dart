import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sound_modem/protocol/transfer.dart';
import 'package:sound_modem/storage/transfer_history.dart';

void main() {
  test('History records serialize locally and load newest first', () async {
    final directory = await _createTestDirectory();
    final store = TransferHistoryStore(
      file: File('${directory.path}${Platform.pathSeparator}history.jsonl'),
    );
    final first = _entry(id: 'first', finishedAt: DateTime.utc(2026, 1, 1));
    final second = _entry(
      id: 'second',
      finishedAt: DateTime.utc(2026, 1, 2),
      direction: TransferDirection.received,
    );

    await Future.wait([store.record(first), store.record(second)]);
    final loaded = await store.load();

    expect(loaded.map((entry) => entry.id), ['second', 'first']);
    expect(loaded.first.direction, TransferDirection.received);
    expect(loaded.first.checksumVerified, isTrue);
    expect(
      await File(
        '${directory.path}${Platform.pathSeparator}history.jsonl',
      ).readAsString(),
      isNot(contains('message contents')),
    );
  });

  test('History rejects completed entries without checksum verification', () {
    expect(
      () => TransferHistoryEntry(
        id: 'invalid',
        name: 'file.bin',
        kind: TransferContentKind.file,
        direction: TransferDirection.sent,
        mode: TransferMode.normal,
        status: TransferStatus.completed,
        checksumVerified: false,
        byteLength: 10,
        packetCount: 1,
        resentPackets: 0,
        finishedAt: DateTime.utc(2026, 1, 1),
      ),
      throwsArgumentError,
    );
  });

  test(
    'Text history does not retain metadata names that could expose content',
    () {
      final metadata = TransferMetadata(
        kind: TransferContentKind.text,
        name: 'private message text',
        mimeType: 'text/plain',
        originalSize: 20,
        transmittedSize: 20,
        packetCount: 1,
        checksum: 1,
        chunkSize: transferChunkSize,
        isCompressed: false,
      );
      final result = TransferResult(
        metadata: metadata,
        status: TransferStatus.completed,
        mode: TransferMode.normal,
        packetCount: 1,
        acknowledgedPackets: 1,
        resentPackets: 0,
        timeouts: 0,
        bytesTransferred: 20,
        checksumVerified: true,
        compressed: false,
      );

      final entry = TransferHistoryEntry.fromResult(
        metadata: metadata,
        result: result,
        direction: TransferDirection.sent,
        finishedAt: DateTime.utc(2026, 1, 1),
      );

      expect(entry.name, isEmpty);
      expect(entry.kind, TransferContentKind.text);
    },
  );

  test(
    'History surfaces corrupted local records instead of discarding them',
    () async {
      final directory = await _createTestDirectory();
      final file = File(
        '${directory.path}${Platform.pathSeparator}history.jsonl',
      );
      await file.writeAsString('not-json\n');

      await expectLater(
        TransferHistoryStore(file: file).load(),
        throwsFormatException,
      );
    },
  );
}

TransferHistoryEntry _entry({
  required String id,
  required DateTime finishedAt,
  TransferDirection direction = TransferDirection.sent,
}) => TransferHistoryEntry(
  id: id,
  name: 'file.bin',
  kind: TransferContentKind.file,
  direction: direction,
  mode: TransferMode.normal,
  status: TransferStatus.completed,
  checksumVerified: true,
  byteLength: 1024,
  packetCount: 1,
  resentPackets: 0,
  finishedAt: finishedAt,
);

Future<Directory> _createTestDirectory() async {
  final directory = Directory(
    'build${Platform.pathSeparator}history-test-'
    '${DateTime.now().microsecondsSinceEpoch}',
  );
  await directory.create(recursive: true);
  addTearDown(() async {
    if (await directory.exists()) await directory.delete(recursive: true);
  });
  return directory;
}
