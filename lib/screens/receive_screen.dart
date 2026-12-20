import 'package:flutter/material.dart';
import 'package:sound_modem/theme/app_theme.dart';

class ReceiveScreen extends StatelessWidget {
  const ReceiveScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<SoundModemColors>()!;
    return Scaffold(
      appBar: AppBar(
        title: const Text('RECEIVE'),
        leading: IconButton(
          tooltip: 'Back',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.hearing, size: 52, color: colors.accent),
                const SizedBox(height: 20),
                Text(
                  'Ready when the audio link is.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Microphone access will only be requested when listening is implemented. No audio is recorded or sent over a network.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colors.secondary,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: null,
                  icon: const Icon(Icons.graphic_eq),
                  label: const Text('LISTENING NOT AVAILABLE YET'),
                ),
                const SizedBox(height: 12),
                Text(
                  'The acoustic receiver is not connected yet.',
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: colors.secondary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
