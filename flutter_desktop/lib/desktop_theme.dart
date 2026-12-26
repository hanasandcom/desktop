import 'dart:io';
import 'package:material_ui/material_ui.dart';

// Source of truth: Sources/Hanasand/Theme/008-DesktopTheme.swift
class DesktopTheme {
  DesktopTheme._(this.name, this.tokens);
  final String name;
  final Map<String, Color> tokens;
  static final palettes = {
    'Obsidian': DesktopTheme._('Obsidian', {
      'background': const Color(0xff0b0c0b),
      'backgroundAlt': const Color(0xff121311),
      'backgroundRaised': const Color(0xff181917),
      'surface': const Color(0xff20211f),
      'surfaceStrong': const Color(0xff292a27),
      'surfaceBorder': const Color(0xff444640),
      'surfaceBorderSoft': const Color(0xff383a35),
      'text': const Color(0xfff1f3ee),
      'textMuted': const Color(0xfff1f3ee).withValues(alpha: 0.72),
      'textSoft': const Color(0xfff1f3ee).withValues(alpha: 0.46),
      'accent': const Color(0xffe25b61),
      'accentSoft': const Color(0xfff1f3ee).withValues(alpha: 0.06),
      'accentAlt': const Color(0xff74806e),
      'success': const Color(0xff87a37a),
      'warning': const Color(0xffc7b777),
      'danger': const Color(0xffd56b6f),
      'grid': const Color(0xfff1f3ee).withValues(alpha: 0.032),
      'ambientPrimary': const Color(0xff4f8469).withValues(alpha: 0.08),
      'ambientSecondary': const Color(0xfff1f3ee).withValues(alpha: 0.025),
      'ambientNeutral': const Color(0xfff1f3ee).withValues(alpha: 0.04),
      'shadow': const Color(0xff000000).withValues(alpha: 0.42),
      'cursorStart': const Color(0xff494947),
      'cursorEnd': const Color(0xff171719),
      'cursorEdge': const Color(0xfffffaf0),
      'cursorGlow': const Color(0xffffefce),
    }),
    'Graphite': DesktopTheme._('Graphite', {
      'background': const Color(0xff101112),
      'backgroundAlt': const Color(0xff17181a),
      'backgroundRaised': const Color(0xff1f2023),
      'surface': const Color(0xff232528),
      'surfaceStrong': const Color(0xff2c2f33),
      'surfaceBorder': const Color(0xff45484e),
      'surfaceBorderSoft': const Color(0xff36393f),
      'text': const Color(0xfff3f5f8),
      'textMuted': const Color(0xfff3f5f8).withValues(alpha: 0.72),
      'textSoft': const Color(0xfff3f5f8).withValues(alpha: 0.46),
      'accent': const Color(0xffe25b61),
      'accentSoft': const Color(0xfff3f5f8).withValues(alpha: 0.06),
      'accentAlt': const Color(0xff8e9695),
      'success': const Color(0xff8ca88e),
      'warning': const Color(0xffc9bc80),
      'danger': const Color(0xffd56b6f),
      'grid': const Color(0xfff3f5f8).withValues(alpha: 0.032),
      'ambientPrimary': const Color(0xff7887aa).withValues(alpha: 0.08),
      'ambientSecondary': const Color(0xff9ba5b5).withValues(alpha: 0.06),
      'ambientNeutral': const Color(0xfff3f5f8).withValues(alpha: 0.04),
      'shadow': const Color(0xff000000).withValues(alpha: 0.42),
      'cursorStart': const Color(0xff505967),
      'cursorEnd': const Color(0xff171b23),
      'cursorEdge': const Color(0xfff3f5f8),
      'cursorGlow': const Color(0xffc7deff),
    }),
    'Light': DesktopTheme._('Light', {
      'background': const Color(0xffe3e5e7),
      'backgroundAlt': const Color(0xffe9ebed),
      'backgroundRaised': const Color(0xfff0f1f2),
      'surface': const Color(0xfff5f5f4),
      'surfaceStrong': const Color(0xffe0e2e5),
      'surfaceBorder': const Color(0xffc5c8cc),
      'surfaceBorderSoft': const Color(0xffd5d7da),
      'text': const Color(0xff24262a),
      'textMuted': const Color(0xff24262a).withValues(alpha: 0.72),
      'textSoft': const Color(0xff24262a).withValues(alpha: 0.50),
      'accent': const Color(0xffe25b61),
      'accentSoft': const Color(0xff24262a).withValues(alpha: 0.055),
      'accentAlt': const Color(0xff56645d),
      'success': const Color(0xff38734a),
      'warning': const Color(0xff806b2f),
      'danger': const Color(0xffb53f45),
      'grid': const Color(0xff24262a).withValues(alpha: 0.035),
      'ambientPrimary': const Color(0xff5f7c68).withValues(alpha: 0.055),
      'ambientSecondary': const Color(0xff24262a).withValues(alpha: 0.025),
      'ambientNeutral': const Color(0xff24262a).withValues(alpha: 0.025),
      'shadow': const Color(0xff181b1e).withValues(alpha: 0.12),
      'cursorStart': const Color(0xffffffff),
      'cursorEnd': const Color(0xffe3e5e7),
      'cursorEdge': const Color(0xff24262a),
      'cursorGlow': const Color(0xfffff4d6),
    }),
  };
  Color get background => tokens['background']!;
  Color get backgroundAlt => tokens['backgroundAlt']!;
  Color get backgroundRaised => tokens['backgroundRaised']!;
  Color get surface => tokens['surface']!;
  Color get surfaceStrong => tokens['surfaceStrong']!;
  Color get surfaceBorder => tokens['surfaceBorder']!;
  Color get surfaceBorderSoft => tokens['surfaceBorderSoft']!;
  Color get text => tokens['text']!;
  Color get textMuted => tokens['textMuted']!;
  Color get textSoft => tokens['textSoft']!;
  Color get accent => tokens['accent']!;
  Color get accentSoft => tokens['accentSoft']!;
  Color get accentAlt => tokens['accentAlt']!;
  Color get success => tokens['success']!;
  Color get warning => tokens['warning']!;
  Color get danger => tokens['danger']!;
  Color get grid => tokens['grid']!;
  Color get ambientPrimary => tokens['ambientPrimary']!;
  Color get ambientSecondary => tokens['ambientSecondary']!;
  Color get ambientNeutral => tokens['ambientNeutral']!;
  Color get shadow => tokens['shadow']!;
  Color get cursorStart => tokens['cursorStart']!;
  Color get cursorEnd => tokens['cursorEnd']!;
  Color get cursorEdge => tokens['cursorEdge']!;
  Color get cursorGlow => tokens['cursorGlow']!;
  Color get backgroundElevated => backgroundRaised;
  Color get sidebar => backgroundAlt;
  Color get sidebarSelected => surfaceStrong;
  Color get commandPanel => backgroundAlt;
  Color get commandBar => backgroundRaised;
  Color get card => surface;
  Color get cardRaised => surfaceStrong;
  Color get field => backgroundRaised;
  Color get divider => surfaceBorderSoft;
  Color get textSecondary => textMuted;
  Color get textTertiary => textSoft;
  Color get green => success;

  bool get isLight => name == 'Light';
  static DesktopTheme of(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return palettes.values.firstWhere((p) => p.background == c.surface,
        orElse: () =>
            palettes[c.brightness == Brightness.light ? 'Light' : 'Obsidian']!);
  }

  ThemeData get data {
    final scheme = ColorScheme(
        brightness: isLight ? Brightness.light : Brightness.dark,
        primary: accent,
        onPrimary: text,
        primaryContainer: surfaceStrong,
        onPrimaryContainer: text,
        secondary: textMuted,
        onSecondary: background,
        secondaryContainer: surfaceStrong,
        onSecondaryContainer: text,
        tertiary: accentAlt,
        onTertiary: text,
        tertiaryContainer: surfaceStrong,
        onTertiaryContainer: text,
        error: danger,
        onError: background,
        errorContainer: surfaceStrong,
        onErrorContainer: danger,
        surface: background,
        onSurface: text,
        onSurfaceVariant: textMuted,
        surfaceContainerLowest: background,
        surfaceContainerLow: backgroundAlt,
        surfaceContainer: surface,
        surfaceContainerHigh: backgroundRaised,
        surfaceContainerHighest: surfaceStrong,
        surfaceDim: backgroundAlt,
        surfaceBright: surfaceStrong,
        surfaceTint: Colors.transparent,
        outline: surfaceBorder,
        outlineVariant: divider,
        shadow: shadow,
        scrim: shadow,
        inverseSurface: text,
        onInverseSurface: background,
        inversePrimary: accent);
    final controlIcons = ButtonStyle(
        iconColor: WidgetStateProperty.resolveWith<Color?>((states) =>
            states.contains(WidgetState.disabled) ? textSoft : null));
    return ThemeData(
        fontFamily:
            Platform.isLinux || Platform.isWindows ? 'Hanasand Inter' : null,
        iconButtonTheme: IconButtonThemeData(style: controlIcons),
        textButtonTheme: TextButtonThemeData(style: controlIcons),
        filledButtonTheme: FilledButtonThemeData(style: controlIcons),
        elevatedButtonTheme: ElevatedButtonThemeData(style: controlIcons),
        outlinedButtonTheme: OutlinedButtonThemeData(style: controlIcons),
        colorScheme: scheme,
        visualDensity: VisualDensity.compact,
        dividerColor: divider,
        disabledColor: textSoft,
        hintColor: textSoft,
        hoverColor: accentSoft,
        shadowColor: shadow,
        focusColor: accentSoft,
        highlightColor: accentSoft,
        splashFactory: NoSplash.splashFactory,
        iconTheme: IconThemeData(color: textMuted),
        dividerTheme: DividerThemeData(color: divider, thickness: .5));
  }
}
