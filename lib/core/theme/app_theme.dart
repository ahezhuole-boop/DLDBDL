import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/core/theme/theme_extensions.dart';
import 'package:hiddify/gen/fonts.gen.dart';
import 'package:hiddify/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';

class AppTheme {
  AppTheme(this.mode, this.fontFamily);
  final AppThemeMode mode;
  final String? fontFamily;

  /// Fonts tried, before the system's, for what a style's own font has no glyph for: the app's font,
  /// so Persian in a text with another font (monospace) is still Shabnam, then the flag font, so a
  /// flag emoji is the same on every platform and Iran's is the lion and sun. Its line box fits in
  /// the app font's: a flag does not make a line taller.
  static final List<String> fontFamilyFallback = fontFamilyFallbackFor(
    apple: PlatformUtils.isIOS || PlatformUtils.isMacOS,
  );

  /// [fontFamilyFallback] with the flag font the platform draws: iOS and macOS need the flags in
  /// another table, which puts them too high on Windows (tool/emoji_sbix). A browser on an Apple
  /// device draws as the other platforms do.
  @visibleForTesting
  static List<String> fontFamilyFallbackFor({required bool apple}) => [
    FontFamily.hiddify,
    if (apple) FontFamily.emojiApple else FontFamily.emoji,
  ];

  /// DLDBDL brand theme: white background, black text, tech-blue accent,
  /// no black border. The system colour scheme is deliberately ignored so
  /// the app looks the same on every phone.
  static const techBlue = Color(0xFF0066FF);

  ThemeData lightTheme(ColorScheme? lightColorScheme) {
    const scheme = ColorScheme.light(
      primary: techBlue,
      onPrimary: Colors.white,
      primaryContainer: Color(0xFFDCE9FF),
      onPrimaryContainer: Color(0xFF001A40),
      secondary: techBlue,
      onSecondary: Colors.white,
      surface: Colors.white,
      onSurface: Colors.black,
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: Color(0xFFF7F9FC),
      surfaceContainer: Color(0xFFF0F4FA),
      surfaceContainerHigh: Color(0xFFE8EEF7),
      surfaceContainerHighest: Color(0xFFDFE8F5),
      outline: Color(0xFFC9D4E3),
      outlineVariant: Color(0xFFE1E9F3),
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: Colors.white,
      appBarTheme: const AppBarThemeData(
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      cardTheme: const CardThemeData(
        color: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
          side: BorderSide(color: Color(0xFFE1E9F3)),
        ),
      ),
      fontFamily: fontFamily,
      fontFamilyFallback: fontFamilyFallback,
      extensions: const <ThemeExtension<dynamic>>{ConnectionButtonTheme.light},
    );
  }

  ThemeData darkTheme(ColorScheme? darkColorScheme) {
    final ColorScheme scheme =
        darkColorScheme ?? ColorScheme.fromSeed(seedColor: techBlue, brightness: Brightness.dark);
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: mode.trueBlack ? Colors.black : scheme.surface,
      fontFamily: fontFamily,
      fontFamilyFallback: fontFamilyFallback,
      extensions: const <ThemeExtension<dynamic>>{ConnectionButtonTheme.light},
    );
  }

  CupertinoThemeData cupertinoThemeData(bool sysDark, ColorScheme? lightColorScheme, ColorScheme? darkColorScheme) {
    final bool isDark = switch (mode) {
      AppThemeMode.system => sysDark,
      AppThemeMode.light => false,
      AppThemeMode.dark => true,
      AppThemeMode.black => true,
    };
    final def = CupertinoThemeData(brightness: isDark ? Brightness.dark : Brightness.light);
    // final def = CupertinoThemeData(brightness: Brightness.dark);

    // return def;
    TextStyle withFonts(TextStyle style) =>
        style.copyWith(fontFamily: fontFamily, fontFamilyFallback: fontFamilyFallback);
    final defaultMaterialTheme = isDark ? darkTheme(darkColorScheme) : lightTheme(lightColorScheme);
    return MaterialBasedCupertinoThemeData(
      materialTheme: defaultMaterialTheme.copyWith(
        cupertinoOverrideTheme: def.copyWith(
          textTheme: CupertinoTextThemeData(
            textStyle: withFonts(def.textTheme.textStyle),
            actionTextStyle: withFonts(def.textTheme.actionTextStyle),
            navActionTextStyle: withFonts(def.textTheme.navActionTextStyle),
            navTitleTextStyle: withFonts(def.textTheme.navTitleTextStyle),
            navLargeTitleTextStyle: withFonts(def.textTheme.navLargeTitleTextStyle),
            pickerTextStyle: withFonts(def.textTheme.pickerTextStyle),
            dateTimePickerTextStyle: withFonts(def.textTheme.dateTimePickerTextStyle),
            tabLabelTextStyle: withFonts(def.textTheme.tabLabelTextStyle),
          ).copyWith(),
          barBackgroundColor: def.barBackgroundColor,
          scaffoldBackgroundColor: def.scaffoldBackgroundColor,
        ),
      ),
    );
  }
}
