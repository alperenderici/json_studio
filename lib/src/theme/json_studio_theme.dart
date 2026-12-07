import 'package:flutter/material.dart';

/// Visual configuration of [JsonStudio].
///
/// By default the theme is derived from the ambient [ThemeData] (light or
/// dark), so the editor follows your app. Pass [JsonStudioTheme.light],
/// [JsonStudioTheme.dark] or [copyWith] for full control.
@immutable
class JsonStudioTheme {
  const JsonStudioTheme({
    required this.background,
    required this.surface,
    required this.border,
    required this.text,
    required this.mutedText,
    required this.accent,
    required this.keyColor,
    required this.stringColor,
    required this.numberColor,
    required this.booleanColor,
    required this.nullColor,
    required this.bracketColor,
    required this.errorColor,
    required this.matchColor,
    required this.activeMatchColor,
    required this.hoverColor,
    required this.selectedColor,
    this.radius = 12,
    this.fontSize = 13,
    this.rowHeight = 34,
    this.indentWidth = 20,
    this.fontFamily,
    this.fontFamilyFallback = _monospaceFallback,
  });

  static const List<String> _monospaceFallback = <String>[
    'JetBrains Mono',
    'Fira Code',
    'SF Mono',
    'Menlo',
    'Consolas',
    'Roboto Mono',
    'Courier New',
    'monospace',
  ];

  final Color background;
  final Color surface;
  final Color border;
  final Color text;
  final Color mutedText;
  final Color accent;

  // Syntax colors (used by both the tree and the text view).
  final Color keyColor;
  final Color stringColor;
  final Color numberColor;
  final Color booleanColor;
  final Color nullColor;
  final Color bracketColor;

  final Color errorColor;
  final Color matchColor;
  final Color activeMatchColor;
  final Color hoverColor;
  final Color selectedColor;

  /// Corner radius of the editor container.
  final double radius;
  final double fontSize;

  /// Height of one row in the tree view. Inline editors are 2 pixels shorter.
  final double rowHeight;

  /// Horizontal indentation per tree level.
  final double indentWidth;

  final String? fontFamily;
  final List<String> fontFamilyFallback;

  /// A clean, light palette.
  factory JsonStudioTheme.light({Color accent = const Color(0xFF4F46E5)}) =>
      JsonStudioTheme(
        background: const Color(0xFFFFFFFF),
        surface: const Color(0xFFF6F7FB),
        border: const Color(0xFFE3E6EF),
        text: const Color(0xFF1F2430),
        mutedText: const Color(0xFF8A92A6),
        accent: accent,
        keyColor: const Color(0xFF3B5BDB),
        stringColor: const Color(0xFF2F9E44),
        numberColor: const Color(0xFFE8590C),
        booleanColor: const Color(0xFF9C36B5),
        nullColor: const Color(0xFF868E96),
        bracketColor: const Color(0xFF5C6370),
        errorColor: const Color(0xFFE03131),
        matchColor: const Color(0x66FFD43B),
        activeMatchColor: const Color(0xCCFF922B),
        hoverColor: const Color(0x0F000000),
        selectedColor: accent.withValues(alpha: 0.10),
      );

  /// A deep, low-glare dark palette.
  factory JsonStudioTheme.dark({Color accent = const Color(0xFF8C9EFF)}) =>
      JsonStudioTheme(
        background: const Color(0xFF14161C),
        surface: const Color(0xFF1B1E26),
        border: const Color(0xFF2A2E3A),
        text: const Color(0xFFE6E9F2),
        mutedText: const Color(0xFF7D8599),
        accent: accent,
        keyColor: const Color(0xFF82AAFF),
        stringColor: const Color(0xFFA6E3A1),
        numberColor: const Color(0xFFFFB86C),
        booleanColor: const Color(0xFFD7A6FF),
        nullColor: const Color(0xFF8B93A7),
        bracketColor: const Color(0xFF9AA3B8),
        errorColor: const Color(0xFFFF6B6B),
        matchColor: const Color(0x55FFD43B),
        activeMatchColor: const Color(0xAAFF922B),
        hoverColor: const Color(0x14FFFFFF),
        selectedColor: accent.withValues(alpha: 0.16),
      );

  /// Derives a theme from the ambient [ThemeData]. [accent] defaults to
  /// `colorScheme.primary`.
  factory JsonStudioTheme.of(BuildContext context, {Color? accent}) {
    final theme = Theme.of(context);
    final color = accent ?? theme.colorScheme.primary;
    return theme.brightness == Brightness.dark
        ? JsonStudioTheme.dark(accent: color)
        : JsonStudioTheme.light(accent: color);
  }

  TextStyle get monoStyle => TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: fontSize,
    color: text,
    height: 1.0,
  );

  JsonStudioTheme copyWith({
    Color? background,
    Color? surface,
    Color? border,
    Color? text,
    Color? mutedText,
    Color? accent,
    Color? keyColor,
    Color? stringColor,
    Color? numberColor,
    Color? booleanColor,
    Color? nullColor,
    Color? bracketColor,
    Color? errorColor,
    Color? matchColor,
    Color? activeMatchColor,
    Color? hoverColor,
    Color? selectedColor,
    double? radius,
    double? fontSize,
    double? rowHeight,
    double? indentWidth,
    String? fontFamily,
    List<String>? fontFamilyFallback,
  }) {
    return JsonStudioTheme(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      border: border ?? this.border,
      text: text ?? this.text,
      mutedText: mutedText ?? this.mutedText,
      accent: accent ?? this.accent,
      keyColor: keyColor ?? this.keyColor,
      stringColor: stringColor ?? this.stringColor,
      numberColor: numberColor ?? this.numberColor,
      booleanColor: booleanColor ?? this.booleanColor,
      nullColor: nullColor ?? this.nullColor,
      bracketColor: bracketColor ?? this.bracketColor,
      errorColor: errorColor ?? this.errorColor,
      matchColor: matchColor ?? this.matchColor,
      activeMatchColor: activeMatchColor ?? this.activeMatchColor,
      hoverColor: hoverColor ?? this.hoverColor,
      selectedColor: selectedColor ?? this.selectedColor,
      radius: radius ?? this.radius,
      fontSize: fontSize ?? this.fontSize,
      rowHeight: rowHeight ?? this.rowHeight,
      indentWidth: indentWidth ?? this.indentWidth,
      fontFamily: fontFamily ?? this.fontFamily,
      fontFamilyFallback: fontFamilyFallback ?? this.fontFamilyFallback,
    );
  }
}
