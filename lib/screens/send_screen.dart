import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sound_modem/audio/audio_adapter.dart';
import 'package:sound_modem/audio/audio_transfer_link.dart';
import 'package:sound_modem/protocol/transfer.dart' as protocol;
import 'package:sound_modem/storage/transfer_history.dart';
import 'package:sound_modem/theme/app_theme.dart';
import 'package:sound_modem/widgets/transfer_event_log.dart';

enum _SendContentKind { text, file }

enum TransferMode {
  safe('Safe', 200),
  normal('Normal', 900),
  fast('Fast', 3000);

  const TransferMode(this.label, this.estimatedBitsPerSecond);

  final String label;
  final int estimatedBitsPerSecond;
}

class SendScreen extends StatefulWidget {
  const SendScreen({
    required this.audio,
    this.pickFile,
    this.recordHistory,
    super.key,
  });

  final AudioAdapter audio;
  final Future<PlatformFile?> Function()? pickFile;
  final Future<void> Function(TransferHistoryEntry entry)? recordHistory;

  @override
  State<SendScreen> createState() => _SendScreenState();
}

class _SendScreenState extends State<SendScreen> {
  static const _textByteLimit = 4 * 1024;
  final _messageController = TextEditingController();
  final Stopwatch _stopwatch = Stopwatch();
  final List<TransferLogEntry> _eventLog = [];
  _SendContentKind _contentKind = _SendContentKind.text;
  PlatformFile? _selectedFile;
  List<int>? _selectedFileBytes;
  String? _fileError;
  String? _transferError;
  String? _historyWarning;
  TransferMode _mode = TransferMode.normal;
  protocol.TransferProgress? _progress;
  protocol.TransferResult? _result;
  AudioTransferLink? _activeLink;
  protocol.TransferCancellation? _cancellation;
  Timer? _elapsedTimer;
  Duration _lastProgressAt = Duration.zero;
  int _lastProgressBytes = 0;
  int _linkRejectedPackets = 0;
  int _linkCorrectedSymbols = 0;
  double? _linkEstimatedSnrDb;
  double? _linkEstimatedBer;
  int _lastProgressAcknowledged = 0;
  int _lastProgressFailures = 0;
  int _lastProgressTimeouts = 0;
  int _lastLoggedRejectedPackets = 0;
  int _lastLoggedCorrectedSymbols = 0;
  double _currentSpeedBitsPerSecond = 0;
  bool _sending = false;
  bool _cancelling = false;

  int get _messageBytes => utf8.encode(_messageController.text).length;

  int get _payloadBytes => switch (_contentKind) {
    _SendContentKind.text => _messageBytes,
    _SendContentKind.file => _selectedFile?.size ?? 0,
  };

  protocol.TransferMode get _protocolMode => switch (_mode) {
    TransferMode.safe => protocol.TransferMode.safe,
    TransferMode.normal => protocol.TransferMode.normal,
    TransferMode.fast => protocol.TransferMode.fast,
  };

  bool get _canSend =>
      !_sending &&
      (_contentKind == _SendContentKind.text
          ? _messageBytes > 0
          : _selectedFile != null);

  String get _timeEstimate {
    if (_payloadBytes == 0) return '—';
    final seconds = (_payloadBytes * 8 / _mode.estimatedBitsPerSecond).ceil();
    if (seconds < 60) return '~$seconds sec';
    final minutes = seconds ~/ 60;
    final remainder = seconds % 60;
    return remainder == 0 ? '~$minutes min' : '~$minutes min ${remainder}s';
  }

  Future<void> _selectFile() async {
    setState(() => _fileError = null);
    try {
      final picker = widget.pickFile;
      final file = picker == null
          ? await _pickFileFromSystem()
          : await picker();
      if (!mounted || file == null) return;
      if (file.size > protocol.maxTransferBytes) {
        setState(() {
          _selectedFile = null;
          _fileError =
              '${file.name} is ${file.size} B. The limit is '
              '${protocol.maxTransferBytes} B.';
        });
        return;
      }
      setState(() {
        _selectedFile = file;
        _selectedFileBytes = null;
        _fileError = null;
      });
    } catch (error) {
      if (mounted) setState(() => _fileError = 'Could not select file: $error');
    }
  }

  Future<PlatformFile?> _pickFileFromSystem() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
      allowMultiple: false,
      withData: false,
      withReadStream: true,
    );
    if (result == null || result.files.isEmpty) return null;
    return result.files.single;
  }

  String _formatBytes(int bytes) =>
      bytes >= 1024 ? '${(bytes / 1024).toStringAsFixed(1)} KB' : '$bytes B';

  Future<List<int>> _readPayload() async {
    if (_contentKind == _SendContentKind.text) {
      return utf8.encode(_messageController.text);
    }

    final file = _selectedFile;
    if (file == null) throw StateError('Choose a file before sending');
    final cached = _selectedFileBytes;
    if (cached != null) return List<int>.unmodifiable(cached);

    final readStream = file.readStream;
    late final List<int> bytes;
    if (readStream != null) {
      final builder = BytesBuilder(copy: false);
      await for (final chunk in readStream) {
        if (builder.length + chunk.length > protocol.maxTransferBytes) {
          throw RangeError(
            'Selected file exceeds the ${protocol.maxTransferBytes} B limit',
          );
        }
        builder.add(chunk);
      }
      bytes = builder.takeBytes();
    } else {
      final data = file.bytes;
      if (data == null) {
        throw StateError(
          'The selected file could not be read. Choose it again.',
        );
      }
      bytes = data;
    }
    if (bytes.length != file.size) {
      throw StateError(
        'The selected file changed while reading '
        '(${bytes.length} B read, ${file.size} B expected)',
      );
    }
    if (bytes.length > protocol.maxTransferBytes) {
      throw RangeError(
        'Selected file exceeds the ${protocol.maxTransferBytes} B limit',
      );
    }
    _selectedFileBytes = List<int>.unmodifiable(bytes);
    return _selectedFileBytes!;
  }

  Future<void> _send() async {
    if (!_canSend) return;
    setState(() {
      _sending = true;
      _cancelling = false;
      _progress = null;
      _result = null;
      _transferError = null;
      _historyWarning = null;
      _linkRejectedPackets = 0;
      _linkCorrectedSymbols = 0;
      _linkEstimatedSnrDb = null;
      _linkEstimatedBer = null;
      _currentSpeedBitsPerSecond = 0;
      _lastProgressAt = Duration.zero;
      _lastProgressBytes = 0;
      _lastProgressAcknowledged = 0;
      _lastProgressFailures = 0;
      _lastProgressTimeouts = 0;
      _lastLoggedRejectedPackets = 0;
      _lastLoggedCorrectedSymbols = 0;
      _eventLog
        ..clear()
        ..add(TransferLogEntry('Preparing transfer'));
    });

    AudioTransferLink? link;
    _cancellation = protocol.TransferCancellation();
    try {
      final payload = await _readPayload();
      final activeLink = AudioTransferLink(audio: widget.audio);
      link = activeLink;
      _activeLink = activeLink;
      await activeLink.start();
      await activeLink.setMode(_protocolMode);
      if (mounted) {
        setState(() => _eventLog.add(TransferLogEntry('Calling receiver')));
      }
      _stopwatch
        ..reset()
        ..start();
      _elapsedTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (!mounted) return;
        setState(() {
          _syncLinkEvents(activeLink);
        });
      });

      final result = await const protocol.ReliableTransferSender().send(
        payload,
        link: activeLink,
        kind: _contentKind == _SendContentKind.text
            ? protocol.TransferContentKind.text
            : protocol.TransferContentKind.file,
        name: _contentKind == _SendContentKind.file ? _selectedFile!.name : '',
        mimeType: _contentKind == _SendContentKind.text
            ? 'text/plain'
            : 'application/octet-stream',
        initialMode: _protocolMode,
        responseTimeout: activeLink.recommendedResponseTimeout,
        cancellation: _cancellation,
        onProgress: _onProgress,
      );
      if (!mounted) return;
      setState(() {
        _syncLinkEvents(activeLink);
        _result = result;
        _eventLog.add(
          TransferLogEntry(
            result.checksumVerified
                ? 'Transfer checksum verified'
                : 'Transfer sent without receiver confirmation',
          ),
        );
      });

      try {
        final entry = TransferHistoryEntry.fromResult(
          metadata: result.metadata,
          result: result,
          direction: TransferDirection.sent,
        );
        await _recordHistory(entry);
      } catch (error) {
        if (mounted) {
          setState(
            () =>
                _historyWarning = 'Transfer history could not be saved: $error',
          );
        }
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _transferError = 'Transfer failed: $error';
          _eventLog.add(TransferLogEntry('Transfer failed'));
        });
      }
    } finally {
      _elapsedTimer?.cancel();
      _elapsedTimer = null;
      _stopwatch.stop();
      try {
        await link?.dispose();
      } catch (error) {
        if (mounted) {
          setState(() {
            final prefix = _transferError == null ? '' : '$_transferError\n';
            _transferError = '${prefix}Audio cleanup failed: $error';
          });
        }
      }
      _activeLink = null;
      _cancellation = null;
      if (mounted) {
        setState(() {
          _sending = false;
          _cancelling = false;
        });
      }
    }
  }

  void _onProgress(protocol.TransferProgress progress) {
    if (!mounted) return;
    final elapsed = _stopwatch.elapsed;
    final elapsedMicros = (elapsed - _lastProgressAt).inMicroseconds;
    final bytesDelta = progress.bytesTransferred - _lastProgressBytes;
    setState(() {
      if (_progress == null) {
        _eventLog.add(
          TransferLogEntry('Handshake complete; data transfer started'),
        );
      }
      if (progress.acknowledgedPackets > _lastProgressAcknowledged) {
        _eventLog.add(
          TransferLogEntry(
            'Packet progress ${progress.acknowledgedPackets} / '
            '${progress.totalPackets}',
          ),
        );
      }
      if (progress.failedPackets > _lastProgressFailures) {
        _eventLog.add(TransferLogEntry('Packet attempt failed'));
      }
      if (progress.timeouts > _lastProgressTimeouts) {
        _eventLog.add(
          TransferLogEntry('Response timeout (${progress.timeouts} total)'),
        );
      }
      _trimEventLog();
      _progress = progress;
      _currentSpeedBitsPerSecond = elapsedMicros > 0
          ? bytesDelta * 8 * Duration.microsecondsPerSecond / elapsedMicros
          : 0;
      _lastProgressAt = elapsed;
      _lastProgressBytes = progress.bytesTransferred;
      _lastProgressAcknowledged = progress.acknowledgedPackets;
      _lastProgressFailures = progress.failedPackets;
      _lastProgressTimeouts = progress.timeouts;
    });
  }

  void _trimEventLog() {
    if (_eventLog.length > 100) {
      _eventLog.removeRange(0, _eventLog.length - 100);
    }
  }

  void _syncLinkEvents(AudioTransferLink link) {
    _linkRejectedPackets = link.rejectedPackets;
    _linkCorrectedSymbols = link.correctedSymbols;
    _linkEstimatedSnrDb = link.estimatedSnrDb;
    _linkEstimatedBer = link.estimatedBer;
    if (_linkRejectedPackets > _lastLoggedRejectedPackets) {
      _eventLog.add(
        TransferLogEntry(
          'Decoder rejected '
          '${_linkRejectedPackets - _lastLoggedRejectedPackets} packet(s)',
        ),
      );
      _lastLoggedRejectedPackets = _linkRejectedPackets;
    }
    if (_linkCorrectedSymbols > _lastLoggedCorrectedSymbols) {
      _eventLog.add(
        TransferLogEntry(
          'FEC corrected '
          '${_linkCorrectedSymbols - _lastLoggedCorrectedSymbols} symbol(s)',
        ),
      );
      _lastLoggedCorrectedSymbols = _linkCorrectedSymbols;
    }
    _trimEventLog();
  }

  Future<void> _recordHistory(TransferHistoryEntry entry) async {
    final callback = widget.recordHistory;
    if (callback != null) {
      await callback(entry);
      return;
    }
    await (await TransferHistoryStore.openLocal()).record(entry);
  }

  void _cancelTransfer() {
    _cancellation?.cancel();
    setState(() {
      _cancelling = true;
      _eventLog.add(TransferLogEntry('Cancellation requested'));
      _trimEventLog();
    });
  }

  String get _elapsedLabel {
    final elapsed = _stopwatch.elapsed;
    final minutes = elapsed.inMinutes.toString().padLeft(2, '0');
    final seconds = (elapsed.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  double get _averageSpeedBitsPerSecond {
    final elapsedMicros = _stopwatch.elapsed.inMicroseconds;
    if (elapsedMicros == 0) return 0;
    final bytes = _result?.bytesTransferred ?? _progress?.bytesTransferred ?? 0;
    return bytes * 8 * Duration.microsecondsPerSecond / elapsedMicros;
  }

  @override
  void dispose() {
    _cancellation?.cancel();
    _elapsedTimer?.cancel();
    final link = _activeLink;
    if (link != null) unawaited(link.dispose());
    _messageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<SoundModemColors>()!;
    return PopScope<Object?>(
      canPop: !_sending,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _sending && !_cancelling) _cancelTransfer();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('SEND'),
          leading: IconButton(
            tooltip: 'Back',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back),
          ),
        ),
        body: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 680;
            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                compact ? 20 : 48,
                16,
                compact ? 20 : 48,
                32,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Prepare a message',
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Send text or a file over the local audio link. Real-device performance has not yet been measured.',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: colors.secondary,
                        ),
                      ),
                      const SizedBox(height: 22),
                      SegmentedButton<_SendContentKind>(
                        segments: const [
                          ButtonSegment(
                            value: _SendContentKind.text,
                            label: Text('TEXT'),
                            icon: Icon(Icons.notes),
                          ),
                          ButtonSegment(
                            value: _SendContentKind.file,
                            label: Text('FILE'),
                            icon: Icon(Icons.attach_file),
                          ),
                        ],
                        selected: {_contentKind},
                        onSelectionChanged: _sending
                            ? null
                            : (selection) => setState(() {
                                _contentKind = selection.first;
                                _fileError = null;
                              }),
                      ),
                      const SizedBox(height: 14),
                      if (_contentKind == _SendContentKind.text) ...[
                        TextField(
                          key: const ValueKey<String>('send-message'),
                          controller: _messageController,
                          enabled: !_sending,
                          maxLines: 6,
                          minLines: 4,
                          inputFormatters: [
                            _Utf8ByteLimitFormatter(_textByteLimit),
                          ],
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Message',
                            hintText: 'Type or paste up to 4 KB of text',
                            alignLabelWithHint: true,
                          ),
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: Text(
                            '$_messageBytes / $_textByteLimit bytes',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: colors.secondary,
                                  fontFamily: 'monospace',
                                ),
                          ),
                        ),
                      ] else ...[
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _sending ? null : _selectFile,
                            icon: const Icon(Icons.folder_open_outlined),
                            label: Text(
                              _selectedFile == null
                                  ? 'CHOOSE A FILE'
                                  : 'CHOOSE A DIFFERENT FILE',
                            ),
                          ),
                        ),
                        if (_selectedFile case final file?) ...[
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: colors.surface,
                              border: Border.all(color: colors.outline),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.insert_drive_file,
                                  color: colors.accent,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        file.name,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(
                                          context,
                                        ).textTheme.titleSmall,
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        _formatBytes(file.size),
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(color: colors.secondary),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Remove selected file',
                                  onPressed: _sending
                                      ? null
                                      : () => setState(() {
                                          _selectedFile = null;
                                          _selectedFileBytes = null;
                                        }),
                                  icon: const Icon(Icons.close),
                                ),
                              ],
                            ),
                          ),
                        ],
                        if (_fileError case final error?) ...[
                          const SizedBox(height: 8),
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              error,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                            ),
                          ),
                        ],
                      ],
                      const SizedBox(height: 22),
                      Text(
                        'TRANSFER MODE',
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.2,
                            ),
                      ),
                      const SizedBox(height: 8),
                      SegmentedButton<TransferMode>(
                        segments: [
                          for (final mode in TransferMode.values)
                            ButtonSegment<TransferMode>(
                              value: mode,
                              label: Text(mode.label),
                            ),
                        ],
                        selected: {_mode},
                        onSelectionChanged: _sending
                            ? null
                            : (selection) =>
                                  setState(() => _mode = selection.first),
                      ),
                      const SizedBox(height: 18),
                      _EstimatePanel(
                        colors: colors,
                        bytes: _payloadBytes,
                        estimate: _timeEstimate,
                        mode: _mode,
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        key: const ValueKey<String>('send-start'),
                        onPressed: _canSend ? _send : null,
                        icon: Icon(_sending ? Icons.sync : Icons.graphic_eq),
                        label: Text(
                          _sending
                              ? _cancelling
                                    ? 'CANCELLING'
                                    : 'SENDING'
                              : 'SEND BY SOUND',
                        ),
                      ),
                      if (_sending) ...[
                        const SizedBox(height: 8),
                        TextButton.icon(
                          onPressed: _cancelling ? null : _cancelTransfer,
                          icon: const Icon(Icons.cancel_outlined),
                          label: const Text('CANCEL TRANSFER'),
                        ),
                      ],
                      if (_sending ||
                          _progress != null ||
                          _result != null ||
                          _transferError != null) ...[
                        const SizedBox(height: 16),
                        _TransferProgressPanel(
                          progress: _progress,
                          result: _result,
                          error: _transferError,
                          elapsed: _elapsedLabel,
                          currentSpeed: _currentSpeedBitsPerSecond,
                          averageSpeed: _averageSpeedBitsPerSecond,
                          rejectedPackets: _linkRejectedPackets,
                          correctedSymbols: _linkCorrectedSymbols,
                          estimatedSnrDb: _linkEstimatedSnrDb,
                          estimatedBer: _linkEstimatedBer,
                          events: _eventLog,
                        ),
                      ],
                      if (_transferError case final error?) ...[
                        const SizedBox(height: 10),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            error,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                          ),
                        ),
                      ],
                      if (_historyWarning case final warning?) ...[
                        const SizedBox(height: 8),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            warning,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: colors.secondary),
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Text(
                        'Check speaker volume and use the Settings test tone before a transfer. Keep the volume comfortable.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.secondary,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'The estimate uses SRS target rates and payload size only. Live speed is measured during transfer; real-device performance remains unverified.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.secondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Utf8ByteLimitFormatter extends TextInputFormatter {
  const _Utf8ByteLimitFormatter(this.maxBytes);

  final int maxBytes;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    return utf8.encode(newValue.text).length <= maxBytes ? newValue : oldValue;
  }
}

class _TransferProgressPanel extends StatelessWidget {
  const _TransferProgressPanel({
    required this.progress,
    required this.result,
    required this.error,
    required this.elapsed,
    required this.currentSpeed,
    required this.averageSpeed,
    required this.rejectedPackets,
    required this.correctedSymbols,
    required this.estimatedSnrDb,
    required this.estimatedBer,
    required this.events,
  });

  final protocol.TransferProgress? progress;
  final protocol.TransferResult? result;
  final String? error;
  final String elapsed;
  final double currentSpeed;
  final double averageSpeed;
  final int rejectedPackets;
  final int correctedSymbols;
  final double? estimatedSnrDb;
  final double? estimatedBer;
  final List<TransferLogEntry> events;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<SoundModemColors>()!;
    final bytes = result?.status == protocol.TransferStatus.cancelled
        ? progress?.bytesTransferred ?? result!.bytesTransferred
        : result?.bytesTransferred ?? progress?.bytesTransferred ?? 0;
    final totalBytes =
        result?.metadata.originalSize ?? progress?.totalBytes ?? 0;
    final totalPackets = result?.packetCount ?? progress?.totalPackets ?? 0;
    final acknowledged =
        result?.acknowledgedPackets ?? progress?.acknowledgedPackets ?? 0;
    final failedPackets = progress?.failedPackets ?? 0;
    final resentPackets = result?.resentPackets ?? progress?.resentPackets ?? 0;
    final timeouts = result?.timeouts ?? progress?.timeouts ?? 0;
    final mode = progress?.mode ?? result?.mode;
    final verified = result?.checksumVerified ?? false;
    final remaining = (totalBytes - bytes).clamp(0, totalBytes).toInt();
    final averageRate = averageSpeed;
    final secondsRemaining = averageRate > 0
        ? (remaining * 8 / averageRate).ceil()
        : null;
    final fraction = result?.status == protocol.TransferStatus.completed
        ? 1.0
        : totalPackets == 0
        ? 0.0
        : (acknowledged / totalPackets).clamp(0.0, 1.0).toDouble();
    final status = error != null
        ? 'FAILED'
        : switch (result?.status) {
            protocol.TransferStatus.completed => 'CHECKSUM VERIFIED',
            protocol.TransferStatus.sentUnconfirmed => 'SENT · UNCONFIRMED',
            protocol.TransferStatus.cancelled => 'CANCELLED',
            null => progress == null ? 'HANDSHAKE' : 'TRANSFER IN PROGRESS',
          };

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: colors.outline),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                verified ? Icons.check_circle_outline : Icons.graphic_eq,
                color: verified ? colors.accent : colors.secondary,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  status,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              Text(
                elapsed,
                style: Theme.of(
                  context,
                ).textTheme.labelMedium?.copyWith(fontFamily: 'monospace'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Semantics(
            label: 'Transfer progress $acknowledged of $totalPackets packets',
            child: LinearProgressIndicator(
              value: fraction,
              minHeight: 8,
              borderRadius: BorderRadius.circular(4),
              backgroundColor: colors.surfaceRaised,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 22,
            runSpacing: 12,
            children: [
              _TransferReadout(
                label: 'TRANSFERRED',
                value:
                    '${_formatTransferBytes(bytes)} / '
                    '${_formatTransferBytes(totalBytes)}',
              ),
              _TransferReadout(
                label: 'REMAINING',
                value: _formatTransferBytes(remaining),
              ),
              _TransferReadout(
                label: 'MODE',
                value: mode?.name.toUpperCase() ?? '—',
              ),
              _TransferReadout(
                label: 'CURRENT SPEED',
                value: _formatRate(currentSpeed),
              ),
              _TransferReadout(
                label: 'AVERAGE SPEED',
                value: _formatRate(averageSpeed),
              ),
              _TransferReadout(
                label: 'TIME LEFT',
                value: secondsRemaining == null
                    ? '—'
                    : _formatSeconds(secondsRemaining),
              ),
              _TransferReadout(
                label: 'PACKETS · OK / FAILED / RESENT',
                value: '$acknowledged / $failedPackets / $resentPackets',
              ),
              _TransferReadout(label: 'TIMEOUTS', value: '$timeouts'),
              _TransferReadout(
                label: 'AUDIO PACKETS REJECTED',
                value: '$rejectedPackets',
              ),
              _TransferReadout(
                label: 'RS CORRECTED SYMBOLS',
                value: '$correctedSymbols',
              ),
              _TransferReadout(
                label: 'EST. SNR',
                value: estimatedSnrDb == null
                    ? '—'
                    : '${estimatedSnrDb!.toStringAsFixed(1)} dB',
              ),
              _TransferReadout(
                label: 'FEC BER EST.',
                value: estimatedBer == null
                    ? '—'
                    : '${(estimatedBer! * 100).toStringAsFixed(4)}%',
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'SNR is estimated from tone bins. BER counts FEC-corrected bits only and may undercount; noise floor is not calibrated.',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: colors.secondary),
          ),
          const SizedBox(height: 12),
          TransferEventLog(entries: events),
        ],
      ),
    );
  }
}

class _TransferReadout extends StatelessWidget {
  const _TransferReadout({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<SoundModemColors>()!;
    return SizedBox(
      width: 136,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: colors.secondary,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(fontFamily: 'monospace'),
          ),
        ],
      ),
    );
  }
}

String _formatTransferBytes(int bytes) =>
    bytes >= 1024 ? '${(bytes / 1024).toStringAsFixed(1)} KB' : '$bytes B';

String _formatRate(double bitsPerSecond) =>
    bitsPerSecond <= 0 || !bitsPerSecond.isFinite
    ? '—'
    : '${bitsPerSecond.toStringAsFixed(0)} bit/s';

String _formatSeconds(int seconds) {
  if (seconds < 60) return '${seconds}s';
  final minutes = seconds ~/ 60;
  final remainder = seconds % 60;
  return remainder == 0 ? '${minutes}m' : '${minutes}m ${remainder}s';
}

class _EstimatePanel extends StatelessWidget {
  const _EstimatePanel({
    required this.colors,
    required this.bytes,
    required this.estimate,
    required this.mode,
  });

  final SoundModemColors colors;
  final int bytes;
  final String estimate;
  final TransferMode mode;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: colors.outline),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        runSpacing: 12,
        spacing: 24,
        children: [
          _EstimateValue(label: 'PAYLOAD', value: '$bytes B'),
          _EstimateValue(label: 'ESTIMATED TIME', value: estimate),
          _EstimateValue(
            label: 'TARGET RATE',
            value: '${mode.estimatedBitsPerSecond} bit/s',
          ),
        ],
      ),
    );
  }
}

class _EstimateValue extends StatelessWidget {
  const _EstimateValue({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<SoundModemColors>()!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: colors.secondary,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontFamily: 'monospace',
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}
