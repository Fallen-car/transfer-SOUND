import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sound_modem/audio/audio_adapter.dart';
import 'package:sound_modem/audio/audio_calibration.dart';
import 'package:sound_modem/theme/app_theme.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    required this.audio,
    required this.selectedTheme,
    required this.onThemeChanged,
    super.key,
  });

  final AudioAdapter audio;
  final SoundTheme selectedTheme;
  final ValueChanged<SoundTheme> onThemeChanged;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  List<AudioInputDevice> _inputDevices = const [];
  List<AudioOutputDevice> _outputDevices = const [];
  String? _selectedInputDeviceId;
  int? _selectedOutputDeviceId;
  AudioCalibrationResult? _calibrationResult;
  String? _errorMessage;
  double _outputVolume = 1;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadOutputDevices());
  }

  Future<void> _loadOutputDevices() async {
    try {
      final devices = await widget.audio.listOutputDevices();
      if (!mounted) return;
      setState(() {
        _outputDevices = devices;
        _errorMessage = null;
      });
    } catch (error) {
      _showError('Could not list speakers: $error');
    }
  }

  Future<void> _loadInputDevices() async {
    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    try {
      if (!await widget.audio.hasMicrophonePermission()) {
        _showError(
          'Microphone access was not granted. Allow it in system settings '
          'before refreshing input devices.',
        );
        return;
      }
      final devices = await widget.audio.listInputDevices();
      if (!mounted) return;
      setState(() => _inputDevices = devices);
    } catch (error) {
      _showError('Could not list microphones: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _selectInputDevice(String? deviceId) async {
    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    try {
      await widget.audio.changeInputDevice(deviceId);
      if (mounted) setState(() => _selectedInputDeviceId = deviceId);
    } catch (error) {
      _showError('Could not select microphone: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _selectOutputDevice(int? deviceId) async {
    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    try {
      await widget.audio.changeOutputDevice(deviceId);
      if (mounted) setState(() => _selectedOutputDeviceId = deviceId);
    } catch (error) {
      _showError('Could not select speaker: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setOutputVolume(double volume) async {
    try {
      await widget.audio.setOutputVolume(volume);
      if (mounted) setState(() => _errorMessage = null);
    } catch (error) {
      _showError('Could not change output volume: $error');
    }
  }

  Future<void> _playTestTone() async {
    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    try {
      await widget.audio.playTestTone();
    } catch (error) {
      _showError('Test tone failed: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runCalibration() async {
    setState(() {
      _busy = true;
      _errorMessage = null;
      _calibrationResult = null;
    });
    try {
      final result = await AudioCalibration(widget.audio).measure();
      if (mounted) setState(() => _calibrationResult = result);
    } on TimeoutException {
      _showError(
        'Calibration received no microphone samples. Check microphone access '
        'and the selected input device.',
      );
    } catch (error) {
      _showError('Calibration failed: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    setState(() => _errorMessage = message);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<SoundModemColors>()!;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 40),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Settings',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Appearance',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth < 480) {
                      return Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          for (final theme in SoundTheme.values)
                            ChoiceChip(
                              label: Text(_themeLabel(theme)),
                              avatar: Icon(
                                Icons.circle,
                                size: 16,
                                color: _themeColor(theme),
                              ),
                              selected: widget.selectedTheme == theme,
                              onSelected: (_) => widget.onThemeChanged(theme),
                            ),
                        ],
                      );
                    }
                    return SegmentedButton<SoundTheme>(
                      segments: const [
                        ButtonSegment(
                          value: SoundTheme.phosphor,
                          label: Text('Green'),
                          icon: Icon(Icons.circle),
                        ),
                        ButtonSegment(
                          value: SoundTheme.amber,
                          label: Text('Amber'),
                          icon: Icon(Icons.circle),
                        ),
                        ButtonSegment(
                          value: SoundTheme.blue,
                          label: Text('Blue'),
                          icon: Icon(Icons.circle),
                        ),
                        ButtonSegment(
                          value: SoundTheme.paper,
                          label: Text('Paper'),
                          icon: Icon(Icons.circle),
                        ),
                      ],
                      selected: {widget.selectedTheme},
                      onSelectionChanged: (selection) =>
                          widget.onThemeChanged(selection.first),
                    );
                  },
                ),
                const SizedBox(height: 28),
                Text('Audio', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    border: Border.all(color: colors.outline),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'DEVICE CHECK',
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.1,
                            ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Microphone capture starts only when you listen or run calibration.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.secondary,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 18),
                      DropdownButtonFormField<int?>(
                        key: const ValueKey<String>('audio-output-device'),
                        initialValue: _selectedOutputDeviceId,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Speaker'),
                        items: [
                          const DropdownMenuItem<int?>(
                            value: null,
                            child: Text('System default'),
                          ),
                          for (final device in _outputDevices)
                            DropdownMenuItem<int?>(
                              value: device.id,
                              child: Text(
                                '${device.name}${device.isDefault ? ' (default)' : ''}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: _busy ? null : _selectOutputDevice,
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          const Icon(Icons.volume_down_outlined, size: 20),
                          Expanded(
                            child: Slider(
                              value: _outputVolume,
                              semanticFormatterCallback: (value) =>
                                  '${(value * 100).round()} percent',
                              onChanged: _busy
                                  ? null
                                  : (value) =>
                                        setState(() => _outputVolume = value),
                              onChangeEnd: _setOutputVolume,
                            ),
                          ),
                          SizedBox(
                            width: 42,
                            child: Text(
                              '${(_outputVolume * 100).round()}%',
                              textAlign: TextAlign.end,
                              style: Theme.of(context).textTheme.labelMedium
                                  ?.copyWith(fontFamily: 'monospace'),
                            ),
                          ),
                        ],
                      ),
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _busy ? null : _playTestTone,
                            icon: const Icon(Icons.volume_up_outlined),
                            label: const Text('PLAY TEST TONE'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _busy ? null : _runCalibration,
                            icon: const Icon(Icons.graphic_eq),
                            label: Text(_busy ? 'WORKING…' : 'CALIBRATE'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: _busy ? null : _loadInputDevices,
                        icon: const Icon(Icons.mic_none),
                        label: const Text('ALLOW & REFRESH MICROPHONES'),
                      ),
                      if (_inputDevices.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        DropdownButtonFormField<String?>(
                          key: const ValueKey<String>('audio-input-device'),
                          initialValue: _selectedInputDeviceId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Microphone',
                          ),
                          items: [
                            const DropdownMenuItem<String?>(
                              value: null,
                              child: Text('System default'),
                            ),
                            for (final device in _inputDevices)
                              DropdownMenuItem<String?>(
                                value: device.id,
                                child: Text(
                                  device.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: _busy ? null : _selectInputDevice,
                        ),
                      ],
                      if (_calibrationResult case final result?) ...[
                        const SizedBox(height: 12),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            '1 kHz received at ${result.toneDbfs.toStringAsFixed(1)} dBFS '
                            '(RMS ${result.rmsDbfs.toStringAsFixed(1)} dBFS).',
                            key: const ValueKey<String>('calibration-result'),
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: colors.accent),
                          ),
                        ),
                      ],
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
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    border: Border.all(color: colors.outline),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.shield_outlined, color: colors.accent),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Sound Modem is designed to work offline. Audio is not encrypted and may be heard by people nearby.',
                          style: Theme.of(
                            context,
                          ).textTheme.bodyMedium?.copyWith(height: 1.45),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  String _themeLabel(SoundTheme theme) => switch (theme) {
    SoundTheme.phosphor => 'Green',
    SoundTheme.amber => 'Amber',
    SoundTheme.blue => 'Blue',
    SoundTheme.paper => 'Paper',
  };

  Color _themeColor(SoundTheme theme) => switch (theme) {
    SoundTheme.phosphor => const Color(0xFFB5E66D),
    SoundTheme.amber => const Color(0xFFFFCC70),
    SoundTheme.blue => const Color(0xFF8FC4FF),
    SoundTheme.paper => const Color(0xFF3B6121),
  };
}
