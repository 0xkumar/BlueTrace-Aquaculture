import 'package:flutter/material.dart';
import '../core/widgets/form_control_design.dart';

abstract final class AquaColors {
  static const ink = Color(0xFF102427);
  static const muted = Color(0xFF526568);
  static const tertiaryText = Color(0xFF637578);
  static const background = Color(0xFFF7FAFA);
  static const surface = Colors.white;
  static const surfaceLow = Color(0xFFF0F5F4);
  static const surfaceHigh = Color(0xFFE6EEEC);
  static const line = Color(0xFFD6E0DF);
  static const inputLine = Color(0xFF809293);
  static const field = Color(0xFFFFFFFF);
  static const brand = Color(0xFF075E73);
  static const calculatorAction = brand;
  static const brandStrong = Color(0xFF064C5C);
  static const brandHighlight = Color(0xFF0A7A86);
  static const brandSoft = Color(0xFFD8EEF2);
  static const onBrandSoft = Color(0xFF12343C);
  static const mist = Color(0xFFF0F5F4);
  static const shadow = Color(0x140A3038);
  static const success = Color(0xFF0B6B45);
  static const successSoft = Color(0xFFD9F2E6);
  static const warning = Color(0xFF8A4B00);
  static const warningSoft = Color(0xFFFFF1CF);
  static const danger = Color(0xFFB42318);
  static const dangerSoft = Color(0xFFFDE3DF);
  static const information = brand;
  static const informationSoft = brandSoft;
  static const lagoonGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [brand, brandHighlight],
  );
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
      fontFamily: 'Noto Sans',
      // Apply to both router pages and screens pushed with MaterialPageRoute.
      // The opening Blue Trace fade has its own transition in the router.
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          ...const PageTransitionsTheme().builders,
          TargetPlatform.android: const _ImmediatePageTransitionsBuilder(),
        },
      ),
      colorScheme: scheme.copyWith(
        primary: AquaColors.brand,
        onPrimary: Colors.white,
        primaryContainer: AquaColors.brandSoft,
        onPrimaryContainer: AquaColors.onBrandSoft,
        secondary: AquaColors.brandStrong,
        onSecondary: Colors.white,
        secondaryContainer: AquaColors.brandSoft,
        onSecondaryContainer: AquaColors.onBrandSoft,
        tertiary: AquaColors.brandHighlight,
        onTertiary: Colors.white,
        tertiaryContainer: AquaColors.brandSoft,
        onTertiaryContainer: AquaColors.onBrandSoft,
        surfaceContainerLowest: AquaColors.surface,
        surfaceContainerLow: AquaColors.surfaceLow,
        surfaceContainer: AquaColors.surfaceLow,
        surfaceContainerHigh: AquaColors.surfaceHigh,
        surfaceContainerHighest: AquaColors.surfaceHigh,
        onSurface: AquaColors.ink,
        onSurfaceVariant: AquaColors.muted,
        outline: AquaColors.inputLine,
        outlineVariant: AquaColors.line,
        error: AquaColors.danger,
        onError: Colors.white,
        errorContainer: AquaColors.dangerSoft,
        onErrorContainer: AquaColors.danger,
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
          fontSize: 24,
          height: 1.25,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.35,
          color: AquaColors.ink,
        ),
        headlineMedium: TextStyle(
          fontSize: 24,
          height: 1.25,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.35,
          color: AquaColors.ink,
        ),
        headlineSmall: TextStyle(
          fontSize: 20,
          height: 1.3,
          fontWeight: FontWeight.w700,
          color: AquaColors.ink,
        ),
        titleLarge: TextStyle(
          fontSize: 20,
          height: 1.3,
          fontWeight: FontWeight.w700,
          color: AquaColors.ink,
        ),
        titleMedium: TextStyle(
          fontSize: 17,
          height: 24 / 17,
          fontWeight: FontWeight.w600,
          color: AquaColors.ink,
        ),
        bodyLarge: TextStyle(fontSize: 16, height: 1.5, color: AquaColors.ink),
        bodyMedium: TextStyle(
          fontSize: 14,
          height: 20 / 14,
          color: AquaColors.muted,
        ),
        bodySmall: TextStyle(
          fontSize: 12,
          height: 16 / 12,
          fontWeight: FontWeight.w500,
          color: AquaColors.tertiaryText,
        ),
        labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
      cardTheme: const CardThemeData(
        margin: EdgeInsets.zero,
        elevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        color: AquaColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
          side: BorderSide(color: AquaColors.line, width: 1.25),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        constraints: FormControlDesign.constraints,
        prefixIconConstraints: FormControlDesign.iconConstraints,
        suffixIconConstraints: FormControlDesign.iconConstraints,
        filled: true,
        fillColor: AquaColors.field,
        labelStyle: const TextStyle(
          fontSize: 13,
          color: AquaColors.ink,
          fontWeight: FontWeight.w600,
        ),
        hintStyle: const TextStyle(
          fontSize: 13,
          color: AquaColors.muted,
          fontWeight: FontWeight.w400,
        ),
        contentPadding: FormControlDesign.padding,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: AquaColors.inputLine, width: 1.2),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: AquaColors.inputLine, width: 1.2),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: AquaColors.brand, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: AquaColors.danger, width: 1.5),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: AquaColors.danger, width: 2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontFamily: 'Noto Sans',
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          foregroundColor: AquaColors.brandStrong,
          side: const BorderSide(color: AquaColors.inputLine, width: 1.2),
          textStyle: const TextStyle(
            fontFamily: 'Noto Sans',
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AquaColors.brand,
          textStyle: const TextStyle(
            fontFamily: 'Noto Sans',
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      tabBarTheme: const TabBarThemeData(
        labelColor: AquaColors.brand,
        unselectedLabelColor: AquaColors.muted,
        indicatorColor: AquaColors.brand,
        dividerColor: AquaColors.line,
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: AquaColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(20)),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AquaColors.surface,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: AquaColors.inputLine,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      textSelectionTheme: const TextSelectionThemeData(
        cursorColor: AquaColors.brand,
        selectionColor: AquaColors.brandSoft,
        selectionHandleColor: AquaColors.brand,
      ),
      navigationBarTheme: const NavigationBarThemeData(
        height: 76,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shadowColor: Colors.transparent,
        indicatorColor: AquaColors.brandSoft,
        iconTheme: WidgetStatePropertyAll(
          IconThemeData(color: AquaColors.brandStrong),
        ),
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(
            color: AquaColors.ink,
            fontWeight: FontWeight.w700,
            fontSize: 12,
          ),
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

class _ImmediatePageTransitionsBuilder extends PageTransitionsBuilder {
  const _ImmediatePageTransitionsBuilder();

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Duration get reverseTransitionDuration => Duration.zero;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}
