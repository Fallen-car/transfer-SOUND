import 'package:flutter/material.dart';

enum SoundTheme { phosphor, amber, blue, paper }

class SoundModemTheme {
  static ThemeData build(SoundTheme theme) {
    final palette = switch (theme) {
      SoundTheme.phosphor => _Palette(
        background: const Color(0xFF10150F),
        surface: const Color(0xFF1A2119),
        surfaceRaised: const Color(0xFF222B20),
        foreground: const Color(0xFFE2E9DC),
        secondary: const Color(0xFFB7C4AF),
        accent: const Color(0xFFB5E66D),
        outline: const Color(0xFF4A5944),
        error: const Color(0xFFFF8B78),
        isLight: false,
      ),
      SoundTheme.amber => _Palette(
        background: const Color(0xFF17120C),
        surface: const Color(0xFF251D12),
        surfaceRaised: const Color(0xFF302516),
        foreground: const Color(0xFFF1E4CF),
        secondary: const Color(0xFFD2BE9D),
        accent: const Color(0xFFFFCC70),
        outline: const Color(0xFF6D5430),
        error: const Color(0xFFFF8B78),
        isLight: false,
      ),
      SoundTheme.blue => _Palette(
        background: const Color(0xFF101722),
        surface: const Color(0xFF182333),
        surfaceRaised: const Color(0xFF202E40),
        foreground: const Color(0xFFE2EAF5),
        secondary: const Color(0xFFB4C3D7),
        accent: const Color(0xFF8FC4FF),
        outline: const Color(0xFF465B75),
        error: const Color(0xFFFF8B78),
        isLight: false,
      ),
      SoundTheme.paper => _Palette(
        background: const Color(0xFFF3F0E7),
        surface: const Color(0xFFFCFAF4),
        surfaceRaised: const Color(0xFFE9E5D9),
        foreground: const Color(0xFF20251D),
        secondary: const Color(0xFF4E5949),
        accent: const Color(0xFF3B6121),
        outline: const Color(0xFF68745D),
        error: const Color(0xFF9A2F20),
        isLight: true,
      ),
    };
    final scheme = ColorScheme(
      brightness: palette.isLight ? Brightness.light : Brightness.dark,
      primary: palette.accent,
      onPrimary: palette.isLight ? Colors.white : const Color(0xFF182014),
      secondary: palette.secondary,
      onSecondary: palette.isLight ? Colors.white : const Color(0xFF1B2118),
      error: palette.error,
      onError: Colors.white,
      surface: palette.background,
      onSurface: palette.foreground,
      surfaceContainerHighest: palette.surface,
      outline: palette.outline,
      outlineVariant: palette.outline.withValues(alpha: 0.65),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: palette.background,
      canvasColor: palette.background,
      dividerColor: palette.outline,
      appBarTheme: AppBarTheme(
        backgroundColor: palette.background,
        foregroundColor: palette.foreground,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          color: palette.foreground,
          fontSize: 14,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.8,
          fontFamily: 'monospace',
        ),
      ),
      textTheme: Typography.material2021().black.apply(
        bodyColor: palette.foreground,
        displayColor: palette.foreground,
        fontFamily: 'Roboto',
      ),
      cardTheme: CardThemeData(
        color: palette.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: palette.outline),
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.surface,
        labelStyle: TextStyle(color: palette.secondary),
        hintStyle: TextStyle(color: palette.secondary),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: palette.outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: palette.outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: palette.accent, width: 2),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: palette.surface,
        indicatorColor: palette.accent.withValues(alpha: 0.18),
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(color: palette.secondary, fontSize: 12),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: palette.surface,
        indicatorColor: palette.accent.withValues(alpha: 0.18),
        selectedIconTheme: IconThemeData(color: palette.accent),
        unselectedIconTheme: IconThemeData(color: palette.secondary),
        selectedLabelTextStyle: TextStyle(
          color: palette.accent,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelTextStyle: TextStyle(color: palette.secondary),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 52),
          foregroundColor: scheme.onPrimary,
          backgroundColor: scheme.primary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: palette.accent),
          ),
          textStyle: const TextStyle(
            fontFamily: 'monospace',
            fontWeight: FontWeight.w700,
            letterSpacing: 1.2,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 52),
          foregroundColor: palette.foreground,
          side: BorderSide(color: palette.outline),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: const TextStyle(
            fontFamily: 'monospace',
            fontWeight: FontWeight.w700,
            letterSpacing: 1.1,
          ),
        ),
      ),
      extensions: [
        SoundModemColors(
          surface: palette.surface,
          surfaceRaised: palette.surfaceRaised,
          secondary: palette.secondary,
          accent: palette.accent,
          outline: palette.outline,
        ),
      ],
    );
  }
}

class SoundModemColors extends ThemeExtension<SoundModemColors> {
  const SoundModemColors({
    required this.surface,
    required this.surfaceRaised,
    required this.secondary,
    required this.accent,
    required this.outline,
  });

  final Color surface;
  final Color surfaceRaised;
  final Color secondary;
  final Color accent;
  final Color outline;

  @override
  SoundModemColors copyWith({
    Color? surface,
    Color? surfaceRaised,
    Color? secondary,
    Color? accent,
    Color? outline,
  }) {
    return SoundModemColors(
      surface: surface ?? this.surface,
      surfaceRaised: surfaceRaised ?? this.surfaceRaised,
      secondary: secondary ?? this.secondary,
      accent: accent ?? this.accent,
      outline: outline ?? this.outline,
    );
  }

  @override
  SoundModemColors lerp(covariant SoundModemColors? other, double t) {
    if (other == null) return this;
    return SoundModemColors(
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceRaised: Color.lerp(surfaceRaised, other.surfaceRaised, t)!,
      secondary: Color.lerp(secondary, other.secondary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      outline: Color.lerp(outline, other.outline, t)!,
    );
  }
}

class _Palette {
  const _Palette({
    required this.background,
    required this.surface,
    required this.surfaceRaised,
    required this.foreground,
    required this.secondary,
    required this.accent,
    required this.outline,
    required this.error,
    required this.isLight,
  });

  final Color background;
  final Color surface;
  final Color surfaceRaised;
  final Color foreground;
  final Color secondary;
  final Color accent;
  final Color outline;
  final Color error;
  final bool isLight;
}
