import 'package:flutter/material.dart';

abstract final class AquaColors {
  static const ink = Color(0xFF193C35);
  static const muted = Color(0xFF526C65);
  static const background = Color(0xFFEDF3EF);
  static const surface = Colors.white;
  static const line = Color(0xFFB0C8BE);
  static const inputLine = Color(0xFF6F9187);
  static const field = Color(0xFFF8FBF9);
  static const brand = Color(0xFF226B59);
  static const brandStrong = Color(0xFF174E42);
  static const brandSoft = Color(0xFFDDEEE5);
  static const mist = Color(0xFFF2F8F4);
  static const shadow = Color(0x14193C35);
  static const success = Color(0xFF157A58);
  static const successSoft = Color(0xFFE7F6EF);
  static const warning = Color(0xFF9D6516);
  static const warningSoft = Color(0xFFFFF2D8);
  static const danger = Color(0xFFB83F47);
  static const dangerSoft = Color(0xFFFFE9EB);
}

abstract final class AquaTheme {
  static ThemeData get light {
    final scheme = ColorScheme.fromSeed(
      seedColor: AquaColors.brand,
      brightness: Brightness.light,
      surface: AquaColors.surface,
    );
    return ThemeData(
      useMaterial3: true,
      fontFamily: 'Roboto',
      colorScheme: scheme.copyWith(
        primary: AquaColors.brand,
        onPrimary: Colors.white,
        primaryContainer: AquaColors.brandSoft,
        onPrimaryContainer: AquaColors.brandStrong,
        secondary: AquaColors.brand,
        secondaryContainer: AquaColors.brandSoft,
        onSecondaryContainer: AquaColors.brandStrong,
        surfaceContainerHighest: AquaColors.mist,
        onSurface: AquaColors.ink,
        onSurfaceVariant: AquaColors.muted,
        outline: AquaColors.inputLine,
        outlineVariant: AquaColors.line,
        error: AquaColors.danger,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AquaColors.background,
        foregroundColor: AquaColors.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      scaffoldBackgroundColor: AquaColors.background,
      dividerColor: AquaColors.line,
      textTheme: const TextTheme(
        headlineLarge: TextStyle(
          fontSize: 30,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.8,
          color: AquaColors.ink,
        ),
        headlineMedium: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.5,
          color: AquaColors.ink,
        ),
        titleLarge: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w800,
          color: AquaColors.ink,
        ),
        titleMedium: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w800,
          color: AquaColors.ink,
        ),
        bodyLarge: TextStyle(fontSize: 16, height: 1.4, color: AquaColors.ink),
        bodyMedium: TextStyle(
          fontSize: 14,
          height: 1.4,
          color: AquaColors.muted,
        ),
        labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
      ),
      cardTheme: const CardThemeData(
        margin: EdgeInsets.zero,
        elevation: 1,
        shadowColor: AquaColors.shadow,
        surfaceTintColor: Colors.transparent,
        color: AquaColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(22)),
          side: BorderSide(color: AquaColors.line, width: 1.25),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AquaColors.field,
        labelStyle: const TextStyle(color: AquaColors.muted),
        hintStyle: const TextStyle(
          color: AquaColors.muted,
          fontWeight: FontWeight.w400,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AquaColors.inputLine, width: 1.2),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AquaColors.inputLine, width: 1.2),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AquaColors.brand, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AquaColors.danger, width: 1.5),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AquaColors.danger, width: 2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
          ),
          textStyle: const TextStyle(
            fontFamily: 'Roboto',
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
          ),
          foregroundColor: AquaColors.brandStrong,
          side: const BorderSide(color: AquaColors.inputLine, width: 1.2),
          textStyle: const TextStyle(
            fontFamily: 'Roboto',
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      navigationBarTheme: const NavigationBarThemeData(
        height: 72,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 3,
        shadowColor: AquaColors.shadow,
        indicatorColor: AquaColors.brandSoft,
        iconTheme: WidgetStatePropertyAll(
          IconThemeData(color: AquaColors.brandStrong),
        ),
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(
            color: AquaColors.ink,
            fontWeight: FontWeight.w700,
            fontSize: 11,
          ),
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
