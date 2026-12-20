import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sound_modem/theme/app_theme.dart';

enum TransferMode {
  safe('Safe', 200),
  normal('Normal', 900),
  fast('Fast', 3000);

  const TransferMode(this.label, this.estimatedBitsPerSecond);

  final String label;
  final int estimatedBitsPerSecond;
}

class SendScreen extends StatefulWidget {
  const SendScreen({super.key});

  @override
  State<SendScreen> createState() => _SendScreenState();
}

class _SendScreenState extends State<SendScreen> {
  static const _textByteLimit = 4 * 1024;
  final _messageController = TextEditingController();
  TransferMode _mode = TransferMode.normal;

  int get _messageBytes => utf8.encode(_messageController.text).length;

  String get _timeEstimate {
    if (_messageBytes == 0) return '—';
    final seconds = (_messageBytes * 8 / _mode.estimatedBitsPerSecond).ceil();
    if (seconds < 60) return '~$seconds sec';
    final minutes = seconds ~/ 60;
    final remainder = seconds % 60;
    return remainder == 0 ? '~$minutes min' : '~$minutes min ${remainder}s';
  }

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
                      'Text is limited to 4 KB. File transfer will be available with the audio link.',
                      style: Theme.of(
                        context,
                      ).textTheme.bodyMedium?.copyWith(color: colors.secondary),
                    ),
                    const SizedBox(height: 22),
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
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: colors.secondary,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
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
                      bytes: _messageBytes,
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
