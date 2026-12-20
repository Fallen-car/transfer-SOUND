import 'package:flutter/material.dart';
import 'package:sound_modem/theme/app_theme.dart';
import 'package:sound_modem/widgets/terminal_action.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    required this.onSend,
    required this.onReceive,
    required this.onChat,
    super.key,
  });

  final VoidCallback onSend;
  final VoidCallback onReceive;
  final VoidCallback onChat;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<SoundModemColors>()!;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 680;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            compact ? 20 : 48,
            28,
            compact ? 20 : 48,
            32,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 980),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'Move data.\nBy sound.',
                      style: Theme.of(context).textTheme.headlineLarge
                          ?.copyWith(
                            fontSize: compact ? 34 : 48,
                            height: 1.08,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -1,
                          ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Send a note or small file between nearby devices—no network needed.',
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: colors.secondary,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 26),
                  _ReadinessPanel(colors: colors),
                  const SizedBox(height: 28),
                  Text(
                    'START A SESSION',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.5,
                      color: colors.secondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (compact) ...[
                    TerminalAction(
                      label: 'SEND',
                      description: 'Choose a message or small file',
                      icon: Icons.call_made,
                      onPressed: onSend,
                      primary: true,
                    ),
                    const SizedBox(height: 10),
                    TerminalAction(
                      label: 'RECEIVE',
                      description: 'Listen for an incoming transfer',
                      icon: Icons.hearing,
                      onPressed: onReceive,
                    ),
                    const SizedBox(height: 10),
                    TerminalAction(
                      label: 'TEXT CHAT',
                      description: 'Exchange short messages',
                      icon: Icons.forum_outlined,
                      onPressed: onChat,
                    ),
                  ] else ...[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TerminalAction(
                            label: 'SEND',
                            description: 'Choose a message or small file',
                            icon: Icons.call_made,
                            onPressed: onSend,
                            primary: true,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: TerminalAction(
                            label: 'RECEIVE',
                            description: 'Listen for an incoming transfer',
                            icon: Icons.hearing,
                            onPressed: onReceive,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TerminalAction(
                      label: 'TEXT CHAT',
                      description: 'Exchange short messages',
                      icon: Icons.forum_outlined,
                      onPressed: onChat,
                    ),
                  ],
                  const SizedBox(height: 24),
                  Text(
                    'Sound is not encrypted. Anyone nearby may hear a transmission.',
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
    );
  }
}

class _ReadinessPanel extends StatelessWidget {
  const _ReadinessPanel({required this.colors});

  final SoundModemColors colors;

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
      child: Row(
        children: [
          Icon(Icons.info_outline, color: colors.accent, size: 21),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'AUDIO LINK AVAILABLE',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Live transfer is connected; real-device performance is unverified.',
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: colors.secondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
