import 'package:flutter/material.dart';
import 'package:sound_modem/theme/app_theme.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    required this.selectedTheme,
    required this.onThemeChanged,
    super.key,
  });

  final SoundTheme selectedTheme;
  final ValueChanged<SoundTheme> onThemeChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<SoundModemColors>()!;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 40),
      children: [
        Text(
          'Settings',
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text('Appearance', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 12),
        SegmentedButton<SoundTheme>(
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
          selected: {selectedTheme},
          onSelectionChanged: (selection) => onThemeChanged(selection.first),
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
    );
  }
}
