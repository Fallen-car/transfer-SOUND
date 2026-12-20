import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sound_modem/protocol/transfer.dart' show maxTransferBytes;
import 'package:sound_modem/theme/app_theme.dart';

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
  const SendScreen({this.pickFile, super.key});

  final Future<PlatformFile?> Function()? pickFile;

  @override
  State<SendScreen> createState() => _SendScreenState();
}

class _SendScreenState extends State<SendScreen> {
  static const _textByteLimit = 4 * 1024;
  final _messageController = TextEditingController();
  _SendContentKind _contentKind = _SendContentKind.text;
  PlatformFile? _selectedFile;
  String? _fileError;
  TransferMode _mode = TransferMode.normal;

  int get _messageBytes => utf8.encode(_messageController.text).length;

  int get _payloadBytes => switch (_contentKind) {
    _SendContentKind.text => _messageBytes,
    _SendContentKind.file => _selectedFile?.size ?? 0,
  };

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
      if (file.size > maxTransferBytes) {
        setState(() {
          _selectedFile = null;
          _fileError =
              '${file.name} is ${file.size} B. The limit is '
              '$maxTransferBytes B.';
        });
        return;
      }
      setState(() {
        _selectedFile = file;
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

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<SoundModemColors>()!;
    return Scaffold(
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
                      'Prepare text up to 4 KB or choose a file up to 100 KB. Live transfer is not connected yet.',
                      style: Theme.of(
                        context,
                      ).textTheme.bodyMedium?.copyWith(color: colors.secondary),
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
                      onSelectionChanged: (selection) => setState(() {
                        _contentKind = selection.first;
                        _fileError = null;
                      }),
                    ),
                    const SizedBox(height: 14),
                    if (_contentKind == _SendContentKind.text) ...[
                      TextField(
                        key: const ValueKey<String>('send-message'),
                        controller: _messageController,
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
                          onPressed: _selectFile,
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
                                  crossAxisAlignment: CrossAxisAlignment.start,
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
                                onPressed: () =>
                                    setState(() => _selectedFile = null),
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
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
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
                      onSelectionChanged: (selection) =>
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
                      onPressed: null,
                      icon: const Icon(Icons.graphic_eq),
                      label: const Text('AUDIO LINK NOT READY'),
                    ),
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
                      'The estimate uses the SRS target rate and payload size only. Actual speed and overhead are not measured yet.',
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: colors.secondary),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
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
