import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:sound_modem/audio/audio_adapter.dart';
import 'package:sound_modem/theme/app_theme.dart';

class ReceiveScreen extends StatefulWidget {
  const ReceiveScreen({required this.audio, super.key});

  final AudioAdapter audio;

  @override
  State<ReceiveScreen> createState() => _ReceiveScreenState();
}

class _ReceiveScreenState extends State<ReceiveScreen> {
  static const _waveformLimit = 256;

  StreamSubscription<Float32List>? _samplesSubscription;
  final List<double> _waveform = [];
  double _inputLevelDbfs = -120;
  String? _errorMessage;
  bool _listening = false;
  bool _busy = false;
  bool _backAfterStop = false;
  bool _stopInProgress = false;

  Future<void> _startListening() async {
    setState(() {
      _busy = true;
      _errorMessage = null;
      _waveform.clear();
      _inputLevelDbfs = -120;
    });
    var captureStarted = false;
    try {
      await widget.audio.startCapture();
      captureStarted = true;
      if (!mounted) {
        await widget.audio.stopCapture();
        return;
      }
      _samplesSubscription = widget.audio.inputSamples.listen(
        _onSamples,
        onError: (Object error, StackTrace stackTrace) {
          if (!mounted) return;
          setState(() {
            _errorMessage = 'Microphone stream failed: $error';
            _listening = false;
            _busy = true;
          });
          unawaited(_stopAfterStreamError());
        },
        onDone: () {
          if (!mounted || !_listening) return;
          setState(() {
            _listening = false;
            _errorMessage = 'Microphone stream ended.';
          });
        },
      );
      setState(() => _listening = true);
    } catch (error) {
      var message = 'Could not start microphone: $error';
      if (captureStarted) {
        try {
          await widget.audio.stopCapture();
        } catch (stopError) {
          message = '$message\nCould not stop microphone: $stopError';
        }
      }
      if (mounted) {
        setState(() {
          _listening = widget.audio.isCapturing;
          _errorMessage = message;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _onSamples(Float32List samples) {
    if (!mounted || samples.isEmpty) return;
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
    setState(() => _inputLevelDbfs = dbfs);
  }

  Future<void> _stopAfterStreamError() async {
    try {
      await widget.audio.stopCapture();
      await _samplesSubscription?.cancel();
      _samplesSubscription = null;
    } catch (error) {
      if (mounted) {
        setState(() {
          _listening = widget.audio.isCapturing;
          _errorMessage = 'Microphone cleanup failed: $error';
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
    });
    try {
      await widget.audio.stopCapture();
      await _samplesSubscription?.cancel();
      _samplesSubscription = null;
    } catch (error) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Could not stop microphone: $error';
          _listening = widget.audio.isCapturing;
        });
      }
    } finally {
      _stopInProgress = false;
      if (mounted) setState(() => _busy = false);
    }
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
    final subscription = _samplesSubscription;
    _samplesSubscription = null;
    if (subscription != null) unawaited(subscription.cancel());
    if (widget.audio.isCapturing) unawaited(widget.audio.stopCapture());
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
                      const SizedBox(height: 18),
                      Text(
                        'The microphone meter is live, but the modem decoder is not connected yet. No received data is interpreted or reported as delivered.',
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
