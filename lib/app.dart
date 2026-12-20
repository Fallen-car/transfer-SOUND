import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sound_modem/audio/audio_adapter.dart';
import 'package:sound_modem/screens/chat_screen.dart';
import 'package:sound_modem/screens/history_screen.dart';
import 'package:sound_modem/screens/home_screen.dart';
import 'package:sound_modem/screens/receive_screen.dart';
import 'package:sound_modem/screens/send_screen.dart';
import 'package:sound_modem/screens/settings_screen.dart';
import 'package:sound_modem/storage/transfer_history.dart';
import 'package:sound_modem/theme/app_theme.dart';

class SoundModemApp extends StatefulWidget {
  const SoundModemApp({this.audioAdapter, this.loadHistory, super.key});

  final AudioAdapter? audioAdapter;
  final Future<List<TransferHistoryEntry>> Function()? loadHistory;

  @override
  State<SoundModemApp> createState() => _SoundModemAppState();
}

class _SoundModemAppState extends State<SoundModemApp> {
  SoundTheme _soundTheme = SoundTheme.phosphor;
  late final AudioAdapter _audioAdapter =
      widget.audioAdapter ?? PlatformAudioAdapter();

  @override
  void dispose() {
    unawaited(_audioAdapter.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Sound Modem',
      debugShowCheckedModeBanner: false,
      theme: SoundModemTheme.build(_soundTheme),
      home: SoundModemShell(
        audio: _audioAdapter,
        theme: _soundTheme,
        onThemeChanged: (theme) => setState(() => _soundTheme = theme),
        loadHistory: widget.loadHistory,
      ),
    );
  }
}

class SoundModemShell extends StatefulWidget {
  const SoundModemShell({
    required this.audio,
    required this.theme,
    required this.onThemeChanged,
    this.loadHistory,
    super.key,
  });

  final AudioAdapter audio;
  final SoundTheme theme;
  final ValueChanged<SoundTheme> onThemeChanged;
  final Future<List<TransferHistoryEntry>> Function()? loadHistory;

  @override
  State<SoundModemShell> createState() => _SoundModemShellState();
}

class _SoundModemShellState extends State<SoundModemShell> {
  int _destination = 0;

  static const _destinations = <_Destination>[
    _Destination('Home', Icons.home_outlined, Icons.home),
    _Destination('History', Icons.receipt_long_outlined, Icons.receipt_long),
    _Destination('Settings', Icons.tune_outlined, Icons.tune),
  ];

  void _selectDestination(int index) {
    setState(() => _destination = index);
  }

  void _openFlow(Widget page) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (context) => page));
  }

  @override
  Widget build(BuildContext context) {
    final expanded = MediaQuery.sizeOf(context).width >= 760;
    final pages = <Widget>[
      HomeScreen(
        onSend: () => _openFlow(SendScreen(audio: widget.audio)),
        onReceive: () => _openFlow(ReceiveScreen(audio: widget.audio)),
        onChat: () => _openFlow(const ChatScreen()),
      ),
      HistoryScreen(loadEntries: widget.loadHistory),
      SettingsScreen(
        audio: widget.audio,
        selectedTheme: widget.theme,
        onThemeChanged: widget.onThemeChanged,
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        titleSpacing: expanded ? 28 : 20,
        title: const Text('SOUND MODEM'),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 20),
            child: _LocalOnlyIndicator(),
          ),
        ],
      ),
      body: Row(
        children: [
          if (expanded)
            Padding(
              padding: const EdgeInsets.only(left: 14, top: 12, bottom: 12),
              child: NavigationRail(
                selectedIndex: _destination,
                onDestinationSelected: _selectDestination,
                labelType: NavigationRailLabelType.all,
                destinations: [
                  for (final item in _destinations)
                    NavigationRailDestination(
                      icon: Icon(item.icon),
                      selectedIcon: Icon(item.selectedIcon),
                      label: Text(item.label),
                    ),
                ],
              ),
            ),
          Expanded(
            child: AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              child: KeyedSubtree(
                key: ValueKey<int>(_destination),
                child: pages[_destination],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: expanded
          ? null
          : NavigationBar(
              selectedIndex: _destination,
              onDestinationSelected: _selectDestination,
              destinations: [
                for (final item in _destinations)
                  NavigationDestination(
                    icon: Icon(item.icon),
                    selectedIcon: Icon(item.selectedIcon),
                    label: item.label,
                  ),
              ],
            ),
    );
  }
}

class _LocalOnlyIndicator extends StatelessWidget {
  const _LocalOnlyIndicator();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Offline by design. No network transfer.',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 9, color: colors.primary),
          const SizedBox(width: 8),
          Text(
            'LOCAL ONLY',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: colors.primary,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.1,
            ),
          ),
        ],
      ),
    );
  }
}

class _Destination {
  const _Destination(this.label, this.icon, this.selectedIcon);

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}
