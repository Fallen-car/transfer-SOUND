import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:sound_modem/audio/audio_adapter.dart';
import 'package:sound_modem/audio/audio_packet_codec.dart';
import 'package:sound_modem/audio/audio_transfer_link.dart';
import 'package:sound_modem/dsp/mfsk.dart';
import 'package:sound_modem/protocol/frame.dart';
import 'package:sound_modem/protocol/transfer.dart' as protocol;
import 'package:sound_modem/storage/transfer_history.dart';
import 'package:sound_modem/theme/app_theme.dart';
import 'package:sound_modem/widgets/transfer_event_log.dart';

typedef ReceivedFileSaver =
    Future<String?> Function(String name, Uint8List bytes);

class ReceiveScreen extends StatefulWidget {
  const ReceiveScreen({
    required this.audio,
    this.recordHistory,
    this.saveFile,
    super.key,
  });

  final AudioAdapter audio;
  final Future<void> Function(TransferHistoryEntry entry)? recordHistory;
  final ReceivedFileSaver? saveFile;

  @override
  State<ReceiveScreen> createState() => _ReceiveScreenState();
}

class _ReceiveScreenState extends State<ReceiveScreen> {
  static const _waveformLimit = 256;
  static const _spectrogramFrameLimit = 48;

  StreamSubscription<AudioLinkError>? _errorSubscription;
  final List<double> _waveform = [];
  final List<Float64List> _spectrogramFrames = [];
  final List<TransferLogEntry> _eventLog = [];
  protocol.TransferReceiver _receiver = protocol.TransferReceiver();
  AudioTransferLink? _activeLink;
  double _inputLevelDbfs = -120;
  DateTime _lastUiUpdate = DateTime.fromMillisecondsSinceEpoch(0);
  int? _sessionId;
  int _lastLoggedRejects = 0;
  String? _errorMessage;
  String? _historyWarning;
  String? _saveMessage;
  MfsKMode? _receivedMode;
  bool _listening = false;
  bool _busy = false;
  bool _backAfterStop = false;
  bool _stopInProgress = false;
  bool _historyRecorded = false;

  Future<void> _startListening() async {
    setState(() {
      _busy = true;
      _errorMessage = null;
      _historyWarning = null;
      _saveMessage = null;
      _waveform.clear();
      _spectrogramFrames.clear();
      _eventLog
        ..clear()
        ..add(TransferLogEntry('Starting microphone'));
      _inputLevelDbfs = -120;
      _receiver = protocol.TransferReceiver();
      _receivedMode = null;
      _sessionId = null;
      _lastLoggedRejects = 0;
      _historyRecorded = false;
    });
    final receiver = _receiver;
    final link = AudioTransferLink(
      audio: widget.audio,
      onPacket: (packet) => _handlePacket(receiver, packet),
      onSamples: _onSamples,
      onSpectrum: _onSpectrum,
    );
    _activeLink = link;
    _errorSubscription = link.errors.listen(
      (error) => _onLinkError(link, error),
    );
    try {
      await link.start();
      if (!mounted) {
        await _releaseLink(link);
        return;
      }
      setState(() {
        _listening = true;
        _eventLog.add(TransferLogEntry('Listening started'));
      });
    } catch (error) {
      var message = 'Could not start audio reception: $error';
      try {
        await _releaseLink(link);
      } catch (cleanupError) {
        message = '$message\nCould not release audio resources: $cleanupError';
      }
      if (mounted) {
        setState(() {
          _listening = false;
          _errorMessage = message;
          _eventLog.add(TransferLogEntry('Microphone start failed'));
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _onSamples(Float32List samples) {
    if (!mounted || samples.isEmpty) return;
    _syncDecoderLog();
    var sumSquares = 0.0;
    for (final sample in samples) {
      sumSquares += sample * sample;
    }
    final rms = math.sqrt(sumSquares / samples.length);
    final dbfs = 20 * math.log(math.max(rms, 1e-6)) / math.ln10;
    final stride = math.max(1, samples.length ~/ 64).toInt();
    for (var index = 0; index < samples.length; index += stride) {
      _waveform.add(samples[index].clamp(-1.0, 1.0));
    }
    if (_waveform.length > _waveformLimit) {
      _waveform.removeRange(0, _waveform.length - _waveformLimit);
    }
    _inputLevelDbfs = dbfs;
    final now = DateTime.now();
    if (now.difference(_lastUiUpdate) < const Duration(milliseconds: 50)) {
      return;
    }
    _lastUiUpdate = now;
    setState(() {});
  }

  void _onSpectrum(Float64List spectrumDbfs) {
    if (!mounted) return;
    _syncDecoderLog();
    _spectrogramFrames.add(Float64List.fromList(spectrumDbfs));
    if (_spectrogramFrames.length > _spectrogramFrameLimit) {
      _spectrogramFrames.removeAt(0);
    }
    final now = DateTime.now();
    if (now.difference(_lastUiUpdate) < const Duration(milliseconds: 50)) {
      return;
    }
    _lastUiUpdate = now;
    setState(() {});
  }

  void _syncDecoderLog() {
    final rejected = _activeLink?.rejectedPackets ?? 0;
    if (rejected <= _lastLoggedRejects) return;
    _eventLog.add(
      TransferLogEntry(
        'Decoder rejected ${rejected - _lastLoggedRejects} packet(s)',
      ),
    );
    _lastLoggedRejects = rejected;
    _trimEventLog();
  }

  void _trimEventLog() {
    if (_eventLog.length > 100) {
      _eventLog.removeRange(0, _eventLog.length - 100);
    }
  }

  SoundFrame? _handlePacket(
    protocol.TransferReceiver receiver,
    AudioPacketDecodeResult packet,
  ) {
    final frame = packet.frame;
    var newSession = false;
    if (frame.type == FrameType.hello && frame.payload.length == 4) {
      final sessionId =
          (frame.payload[0] << 24) |
          (frame.payload[1] << 16) |
          (frame.payload[2] << 8) |
          frame.payload[3];
      if (_sessionId != sessionId) {
        _sessionId = sessionId;
        _historyRecorded = false;
        newSession = true;
      }
    }
    final receivedPacketsBefore = receiver.receivedPacketCount;
    final response = receiver.handleFrame(frame);
    final receipt = receiver.receipt;
    if (mounted) {
      setState(() {
        if (newSession) {
          _eventLog
            ..clear()
            ..add(TransferLogEntry('Handshake received'));
        }
        if (packet.correctedSymbols > 0) {
          _eventLog.add(
            TransferLogEntry(
              'FEC corrected ${packet.correctedSymbols} symbol(s)',
            ),
          );
        }
        switch (frame.type) {
          case FrameType.hello:
            break;
          case FrameType.metadata:
            _eventLog.add(TransferLogEntry('Transfer metadata received'));
          case FrameType.data:
            if (receiver.receivedPacketCount > receivedPacketsBefore) {
              _eventLog.add(
                TransferLogEntry(
                  'Packet ${receiver.receivedPacketCount} received',
                ),
              );
            }
          case FrameType.end:
            _eventLog.add(
              TransferLogEntry(
                receipt != null
                    ? 'Final checksum verified'
                    : receiver.status == protocol.ReceiverStatus.failed
                    ? 'Final checksum failed'
                    : 'Verifying final checksum',
              ),
            );
          case FrameType.cancel:
            _eventLog.add(TransferLogEntry('Sender cancelled transfer'));
          case FrameType.acknowledgement:
          case FrameType.negativeAcknowledgement:
            break;
        }
        _trimEventLog();
        _receivedMode = packet.mode;
        if (newSession) {
          _errorMessage = null;
          _historyWarning = null;
          _saveMessage = null;
        }
      });
    }
    if (receipt != null && !_historyRecorded) {
      _historyRecorded = true;
      unawaited(
        _recordReceivedHistory(receipt, packet.mode, receiver.resentPackets),
      );
    }
    return response;
  }

  void _onLinkError(AudioTransferLink link, AudioLinkError error) {
    if (!mounted) return;
    setState(() {
      _errorMessage = 'Audio reception failed: ${error.error}';
      _listening = false;
      _busy = true;
      _eventLog.add(TransferLogEntry('Audio error: ${error.error}'));
      _trimEventLog();
    });
    unawaited(_stopAfterStreamError(link));
  }

  Future<void> _stopAfterStreamError(AudioTransferLink link) async {
    try {
      await _releaseLink(link);
    } catch (error) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Audio cleanup failed: $error';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stopListening() async {
    if (_stopInProgress) return;
    _stopInProgress = true;
    setState(() {
      _busy = true;
      _listening = false;
      _errorMessage = null;
      if (_activeLink?.isListening ?? false) {
        _eventLog.add(TransferLogEntry('Listening stopped'));
      }
      _trimEventLog();
    });
    try {
      final link = _activeLink;
      if (link != null) await _releaseLink(link);
    } catch (error) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Could not stop audio reception: $error';
          _listening = _activeLink?.isListening ?? false;
        });
      }
    } finally {
      _stopInProgress = false;
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _releaseLink(AudioTransferLink link) async {
    try {
      await link.dispose();
    } finally {
      if (identical(_activeLink, link)) _activeLink = null;
      await _errorSubscription?.cancel();
      _errorSubscription = null;
    }
  }

  Future<void> _recordReceivedHistory(
    protocol.TransferReceipt receipt,
    MfsKMode mode,
    int resentPackets,
  ) async {
    final finishedAt = DateTime.now().toUtc();
    final entry = TransferHistoryEntry(
      id: finishedAt.microsecondsSinceEpoch.toString(),
      name: receipt.metadata.kind == protocol.TransferContentKind.file
          ? receipt.metadata.name
          : '',
      kind: receipt.metadata.kind,
      direction: TransferDirection.received,
      mode: switch (mode) {
        MfsKMode.safe => protocol.TransferMode.safe,
        MfsKMode.normal => protocol.TransferMode.normal,
        MfsKMode.fast => protocol.TransferMode.fast,
      },
      status: protocol.TransferStatus.completed,
      checksumVerified: true,
      byteLength: receipt.metadata.originalSize,
      packetCount: receipt.metadata.packetCount,
      resentPackets: resentPackets,
      finishedAt: finishedAt,
    );
    try {
      final callback = widget.recordHistory;
      if (callback != null) {
        await callback(entry);
      } else {
        await (await TransferHistoryStore.openLocal()).record(entry);
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _historyWarning = 'Transfer history could not be saved: $error',
        );
      }
    }
  }

  Future<void> _saveReceivedFile() async {
    final receipt = _receiver.receipt;
    if (_busy ||
        receipt == null ||
        receipt.metadata.kind != protocol.TransferContentKind.file) {
      return;
    }
    setState(() {
      _busy = true;
      _errorMessage = null;
      _saveMessage = null;
    });
    try {
      final bytes = Uint8List.fromList(receipt.payload);
      final saver = widget.saveFile ?? _saveWithPicker;
      final path = await saver(_safeFileName(receipt.metadata.name), bytes);
      if (mounted && path != null) {
        setState(() => _saveMessage = 'Saved to $path');
      }
    } catch (error) {
      if (mounted) {
        setState(() => _errorMessage = 'Could not save received file: $error');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _saveWithPicker(String name, Uint8List bytes) =>
      FilePicker.platform.saveFile(
        dialogTitle: 'Save received file',
        fileName: _safeFileName(name),
        bytes: bytes,
      );

  String _safeFileName(String name) {
    final basename = name.replaceAll('\\', '/').split('/').last;
    return basename.isEmpty || basename == '.' || basename == '..'
        ? 'received.bin'
        : basename;
  }

  Future<void> _stopThenReturn() async {
    if (_backAfterStop) return;
    _backAfterStop = true;
    await _stopListening();
    if (mounted && !_listening) Navigator.of(context).pop();
    _backAfterStop = false;
  }

  @override
  void dispose() {
    final link = _activeLink;
    _activeLink = null;
    if (link != null) unawaited(link.dispose());
    final subscription = _errorSubscription;
    _errorSubscription = null;
    if (subscription != null) unawaited(subscription.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<SoundModemColors>()!;
    final level = ((_inputLevelDbfs + 60) / 60).clamp(0.0, 1.0);
    return PopScope<Object?>(
      canPop: !_listening,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _listening) unawaited(_stopThenReturn());
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('RECEIVE'),
          leading: IconButton(
            tooltip: 'Back',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back),
          ),
        ),
        body: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 600;
            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                compact ? 20 : 32,
                16,
                compact ? 20 : 32,
                32,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Ready when the audio link is.',
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Listening uses your microphone only while this session is active.',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: colors.secondary,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 22),
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: colors.surface,
                          border: Border.all(color: colors.outline),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final status = Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      _listening
                                          ? Icons.circle
                                          : Icons.circle_outlined,
                                      size: 12,
                                      color: _listening
                                          ? colors.accent
                                          : colors.secondary,
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      _listening
                                          ? 'MICROPHONE ACTIVE'
                                          : 'MICROPHONE IDLE',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelMedium
                                          ?.copyWith(
                                            fontFamily: 'monospace',
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 0.8,
                                          ),
                                    ),
                                  ],
                                );
                                final levelText = Text(
                                  '${_inputLevelDbfs.toStringAsFixed(1)} dBFS',
                                  key: const ValueKey<String>(
                                    'receive-input-level',
                                  ),
                                  style: Theme.of(context).textTheme.labelMedium
                                      ?.copyWith(fontFamily: 'monospace'),
                                );
                                if (constraints.maxWidth < 400) {
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      status,
                                      const SizedBox(height: 8),
                                      levelText,
                                    ],
                                  );
                                }
                                return Row(
                                  children: [status, const Spacer(), levelText],
                                );
                              },
                            ),
                            const SizedBox(height: 16),
                            SizedBox(
                              height: 116,
                              width: double.infinity,
                              child: CustomPaint(
                                painter: _WaveformPainter(
                                  samples: List<double>.unmodifiable(_waveform),
                                  color: colors.accent,
                                  gridColor: colors.outline,
                                ),
                                child: Center(
                                  child: _waveform.isEmpty
                                      ? Text(
                                          'LIVE INPUT WAVEFORM',
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelSmall
                                              ?.copyWith(
                                                color: colors.secondary,
                                                fontFamily: 'monospace',
                                                letterSpacing: 1,
                                              ),
                                        )
                                      : null,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Semantics(
                              label: 'Live microphone spectrogram in dBFS',
                              child: SizedBox(
                                height: 88,
                                width: double.infinity,
                                child: CustomPaint(
                                  painter: _SpectrogramPainter(
                                    frames: List<Float64List>.unmodifiable(
                                      _spectrogramFrames,
                                    ),
                                    background: colors.surfaceRaised,
                                    gridColor: colors.outline,
                                    signalColor: colors.accent,
                                  ),
                                  child: Center(
                                    child: _spectrogramFrames.isEmpty
                                        ? Text(
                                            'LIVE SPECTROGRAM · dBFS',
                                            style: Theme.of(context)
                                                .textTheme
                                                .labelSmall
                                                ?.copyWith(
                                                  color: colors.secondary,
                                                  fontFamily: 'monospace',
                                                  letterSpacing: 0.6,
                                                ),
                                          )
                                        : null,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),
                            Semantics(
                              label:
                                  'Microphone input level ${_inputLevelDbfs.toStringAsFixed(1)} dBFS',
                              child: LinearProgressIndicator(
                                value: level,
                                minHeight: 8,
                                borderRadius: BorderRadius.circular(4),
                                backgroundColor: colors.surfaceRaised,
                              ),
                            ),
                            const SizedBox(height: 18),
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                key: const ValueKey<String>(
                                  'receive-listening-toggle',
                                ),
                                onPressed: _busy
                                    ? null
                                    : _listening
                                    ? _stopListening
                                    : _startListening,
                                icon: Icon(
                                  _listening ? Icons.stop : Icons.hearing,
                                ),
                                label: Text(
                                  _busy
                                      ? 'PLEASE WAIT'
                                      : _listening
                                      ? 'STOP LISTENING'
                                      : 'START LISTENING',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_errorMessage case final message?) ...[
                        const SizedBox(height: 12),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            message,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                          ),
                        ),
                      ],
                      if (_receiver.metadata case final metadata?) ...[
                        const SizedBox(height: 16),
                        _ReceiveTransferPanel(
                          receiver: _receiver,
                          mode: _receivedMode,
                          rejectedPackets: _activeLink?.rejectedPackets ?? 0,
                          correctedSymbols: _activeLink?.correctedSymbols ?? 0,
                          estimatedSnrDb: _activeLink?.estimatedSnrDb,
                          estimatedBer: _activeLink?.estimatedBer,
                        ),
                        if (_receiver.receipt case final receipt?) ...[
                          const SizedBox(height: 12),
                          if (receipt.metadata.kind ==
                              protocol.TransferContentKind.text)
                            SelectableText(
                              utf8.decode(
                                receipt.payload,
                                allowMalformed: true,
                              ),
                              style: Theme.of(context).textTheme.bodyMedium,
                            )
                          else
                            Wrap(
                              spacing: 12,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  metadata.name,
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                FilledButton.tonalIcon(
                                  onPressed: _busy ? null : _saveReceivedFile,
                                  icon: const Icon(Icons.save_alt),
                                  label: const Text('SAVE RECEIVED FILE'),
                                ),
                              ],
                            ),
                        ],
                      ],
                      if (_listening || _eventLog.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        TransferEventLog(entries: _eventLog),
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
                      if (_saveMessage case final message?) ...[
                        const SizedBox(height: 8),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            message,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: colors.accent),
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      Text(
                        'Packet decoding runs off the UI thread. Received content is shown or saved only after the final checksum matches.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.secondary,
                          height: 1.45,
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

class _ReceiveTransferPanel extends StatelessWidget {
  const _ReceiveTransferPanel({
    required this.receiver,
    required this.mode,
    required this.rejectedPackets,
    required this.correctedSymbols,
    required this.estimatedSnrDb,
    required this.estimatedBer,
  });

  final protocol.TransferReceiver receiver;
  final MfsKMode? mode;
  final int rejectedPackets;
  final int correctedSymbols;
  final double? estimatedSnrDb;
  final double? estimatedBer;

  @override
  Widget build(BuildContext context) {
    final metadata = receiver.metadata!;
    final colors = Theme.of(context).extension<SoundModemColors>()!;
    final complete =
        receiver.status == protocol.ReceiverStatus.completed &&
        receiver.receipt != null;
    final statusLabel = switch (receiver.status) {
      protocol.ReceiverStatus.idle => 'WAITING FOR DATA',
      protocol.ReceiverStatus.receiving => 'RECEIVING',
      protocol.ReceiverStatus.completed when complete => 'CHECKSUM VERIFIED',
      protocol.ReceiverStatus.completed => 'VERIFYING',
      protocol.ReceiverStatus.cancelled => 'CANCELLED',
      protocol.ReceiverStatus.failed => 'TRANSFER FAILED',
    };
    final statusColor = receiver.status == protocol.ReceiverStatus.failed
        ? Theme.of(context).colorScheme.error
        : complete
        ? colors.accent
        : colors.secondary;
    final packetCount = receiver.receivedPacketCount;
    final totalPackets = metadata.packetCount;
    final progress = totalPackets == 0
        ? (complete ? 1.0 : 0.0)
        : (packetCount / totalPackets).clamp(0.0, 1.0);
    final title = metadata.kind == protocol.TransferContentKind.file
        ? metadata.name
        : 'Incoming text';
    final modeLabel = switch (mode) {
      MfsKMode.safe => 'SAFE',
      MfsKMode.normal => 'NORMAL',
      MfsKMode.fast => 'FAST',
      null => '—',
    };

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceRaised,
        border: Border.all(color: colors.outline),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleSmall),
              Text(
                statusLabel,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: statusColor,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
              ),
            ],
          ),
          if (receiver.status == protocol.ReceiverStatus.failed) ...[
            const SizedBox(height: 8),
            Text(
              'The final checksum did not match. The received content was discarded.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
          const SizedBox(height: 12),
          LinearProgressIndicator(
            value: progress,
            minHeight: 6,
            borderRadius: BorderRadius.circular(3),
            backgroundColor: colors.surface,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 18,
            runSpacing: 6,
            children: [
              _ReceiveMetric(
                label: 'DATA',
                value: '$packetCount / $totalPackets packets',
              ),
              _ReceiveMetric(
                label: 'SIZE',
                value: '${metadata.originalSize} bytes',
              ),
              _ReceiveMetric(label: 'MODE', value: modeLabel),
              _ReceiveMetric(
                label: 'EST. SNR',
                value: estimatedSnrDb == null
                    ? '—'
                    : '${estimatedSnrDb!.toStringAsFixed(1)} dB',
              ),
              _ReceiveMetric(
                label: 'FEC BER EST.',
                value: estimatedBer == null
                    ? '—'
                    : '${(estimatedBer! * 100).toStringAsFixed(4)}%',
              ),
              if (rejectedPackets > 0)
                _ReceiveMetric(
                  label: 'REJECTED',
                  value: '$rejectedPackets packets',
                ),
              if (correctedSymbols > 0)
                _ReceiveMetric(
                  label: 'RS CORRECTED',
                  value: '$correctedSymbols symbols',
                ),
              if (receiver.resentPackets > 0)
                _ReceiveMetric(
                  label: 'DUPLICATES',
                  value: '${receiver.resentPackets} resent',
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'SNR uses tone bins. BER counts corrected bits only and may undercount; noise floor is not calibrated.',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: colors.secondary),
          ),
        ],
      ),
    );
  }
}

class _ReceiveMetric extends StatelessWidget {
  const _ReceiveMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<SoundModemColors>()!;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label ',
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: colors.secondary,
            fontFamily: 'monospace',
          ),
        ),
        Text(
          value,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            fontFamily: 'monospace',
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _SpectrogramPainter extends CustomPainter {
  const _SpectrogramPainter({
    required this.frames,
    required this.background,
    required this.gridColor,
    required this.signalColor,
  });

  final List<Float64List> frames;
  final Color background;
  final Color gridColor;
  final Color signalColor;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = background);
    if (frames.isEmpty) return;

    final binCount = frames.first.length;
    final frameWidth = size.width / frames.length;
    final binHeight = size.height / binCount;
    for (var frameIndex = 0; frameIndex < frames.length; frameIndex++) {
      final values = frames[frameIndex];
      final left = frameIndex * frameWidth;
      for (var bin = 0; bin < values.length; bin++) {
        final intensity = ((values[bin] + 90) / 75).clamp(0.0, 1.0);
        final color = Color.lerp(background, signalColor, intensity)!;
        canvas.drawRect(
          Rect.fromLTWH(
            left,
            size.height - (bin + 1) * binHeight,
            frameWidth + 0.5,
            binHeight + 0.5,
          ),
          Paint()..color = color,
        );
      }
    }

    final grid = Paint()
      ..color = gridColor.withValues(alpha: 0.5)
      ..strokeWidth = 1;
    for (var division = 1; division < 4; division++) {
      final y = size.height * division / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    for (var division = 1; division < 4; division++) {
      final x = size.width * division / 4;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
  }

  @override
  bool shouldRepaint(covariant _SpectrogramPainter oldDelegate) =>
      oldDelegate.frames != frames ||
      oldDelegate.background != background ||
      oldDelegate.gridColor != gridColor ||
      oldDelegate.signalColor != signalColor;
}

class _WaveformPainter extends CustomPainter {
  const _WaveformPainter({
    required this.samples,
    required this.color,
    required this.gridColor,
  });

  final List<double> samples;
  final Color color;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    final midline = size.height / 2;
    final grid = Paint()
      ..color = gridColor.withValues(alpha: 0.45)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, midline), Offset(size.width, midline), grid);
    for (var division = 1; division < 4; division++) {
      final x = size.width * division / 4;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    if (samples.length < 2) return;

    final line = Paint()
      ..color = color
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final path = Path();
    for (var index = 0; index < samples.length; index++) {
      final x = size.width * index / (samples.length - 1);
      final y = midline - samples[index] * size.height * 0.44;
      if (index == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, line);
  }

  @override
  bool shouldRepaint(covariant _WaveformPainter oldDelegate) =>
      oldDelegate.samples != samples ||
      oldDelegate.color != color ||
      oldDelegate.gridColor != gridColor;
}
