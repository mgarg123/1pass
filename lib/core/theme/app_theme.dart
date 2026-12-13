import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppColors {
  AppColors._();

  static const Color primary = Color(0xFF8B5CF6);
  static const Color primaryLight = Color(0xFFC4B5FD);
  static const Color primaryContainer = Color(0xFF281E45);

  static const Color canvas = Color(0xFF050507);
  static const Color navBar = Color(0xFF0B0B0F);
  static const Color surface = Color(0xFF111116);
  static const Color surfaceElevated = Color(0xFF17171E);
  static const Color surfaceHighlight = Color(0xFF1F1F28);

  static const Color textPrimary = Color(0xFFF4F4F6);
  static const Color textSecondary = Color(0xFFA1A1AA);
  static const Color textMuted = Color(0xFF71717A);

  static const Color navUnselected = Color(0xFF8E8E9A);
  static const Color border = Color(0x14FFFFFF);
  static const Color borderStrong = Color(0x24FFFFFF);

  static const Color success = Color(0xFF34D399);
  static const Color warning = Color(0xFFF59E0B);
  static const Color danger = Color(0xFFEF4444);
  static const Color favorite = Color(0xFFFBBF24);
}

class AppTheme {
  AppTheme._();

  /// Returns a crisp, accessible icon accent on dark violet-tinted indicators.
  static Color selectedNavIconColor(Color primaryColor) {
    return Color.lerp(primaryColor, Colors.white, 0.45) ?? AppColors.primaryLight;
  }

  static NavigationBarThemeData navigationBarTheme(Color primaryColor) {
    final selectedIconColor = selectedNavIconColor(primaryColor);

    return NavigationBarThemeData(
      backgroundColor: AppColors.navBar,
      surfaceTintColor: Colors.transparent,
      indicatorColor: primaryColor.withValues(alpha: 0.24),
      indicatorShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      height: 68,
      elevation: 0,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      iconTheme: WidgetStateProperty.resolveWith<IconThemeData>((states) {
        final isSelected = states.contains(WidgetState.selected);
        return IconThemeData(
          size: 22,
          color: isSelected ? selectedIconColor : AppColors.navUnselected,
        );
      }),
      labelTextStyle: WidgetStateProperty.resolveWith<TextStyle>((states) {
        final isSelected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 12,
          fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
          letterSpacing: 0.1,
          color: isSelected ? AppColors.textPrimary : AppColors.navUnselected,
        );
      }),
    );
  }

  static NavigationRailThemeData navigationRailTheme(Color primaryColor) {
    final selectedIconColor = selectedNavIconColor(primaryColor);

    return NavigationRailThemeData(
      backgroundColor: AppColors.navBar,
      indicatorColor: primaryColor.withValues(alpha: 0.24),
      indicatorShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      minWidth: 84,
      useIndicator: true,
      labelType: NavigationRailLabelType.all,
      selectedIconTheme: IconThemeData(
        color: selectedIconColor,
        size: 22,
      ),
      unselectedIconTheme: const IconThemeData(
        color: AppColors.navUnselected,
        size: 22,
      ),
      selectedLabelTextStyle: const TextStyle(
        color: AppColors.textPrimary,
        fontSize: 12,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
      ),
      unselectedLabelTextStyle: const TextStyle(
        color: AppColors.navUnselected,
        fontSize: 12,
        fontWeight: FontWeight.w500,
      ),
    );
  }

  static ThemeData darkTheme({bool useGoogleFonts = true}) {
    final baseTheme = ThemeData.dark(useMaterial3: true);
    const primaryColor = AppColors.primary;

    final baseTextTheme = useGoogleFonts
        ? GoogleFonts.interTextTheme(baseTheme.textTheme)
        : baseTheme.textTheme;

    TextStyle interStyle({
      Color? color,
      double? fontSize,
      FontWeight? fontWeight,
      double? letterSpacing,
    }) {
      if (useGoogleFonts) {
        return GoogleFonts.inter(
          color: color,
          fontSize: fontSize,
          fontWeight: fontWeight,
          letterSpacing: letterSpacing,
        );
      }
      return TextStyle(
        color: color,
        fontSize: fontSize,
        fontWeight: fontWeight,
        letterSpacing: letterSpacing,
      );
    }

    return baseTheme.copyWith(
      scaffoldBackgroundColor: AppColors.canvas,
      colorScheme: const ColorScheme.dark(
        primary: primaryColor,
        onPrimary: Colors.white,
        primaryContainer: AppColors.primaryContainer,
        onPrimaryContainer: Color(0xFFEDE9FE),
        secondary: Color(0xFFA78BFA),
        onSecondary: Color(0xFF140B29),
        secondaryContainer: AppColors.primaryContainer,
        onSecondaryContainer: Color(0xFFEDE9FE),
        surface: AppColors.surface,
        onSurface: AppColors.textPrimary,
        onSurfaceVariant: AppColors.textSecondary,
        surfaceContainerLowest: AppColors.canvas,
        surfaceContainerLow: AppColors.navBar,
        surfaceContainer: AppColors.surface,
        surfaceContainerHigh: AppColors.surfaceElevated,
        surfaceContainerHighest: AppColors.surfaceHighlight,
        outline: Color(0xFF2B2B36),
        outlineVariant: Color(0xFF1E1E26),
        error: AppColors.danger,
        onError: Colors.white,
      ),
      textTheme: baseTextTheme.copyWith(
        displayLarge: interStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold),
        displayMedium: interStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold),
        titleLarge: interStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w600),
        bodyLarge: interStyle(color: AppColors.textPrimary),
        bodyMedium: interStyle(color: AppColors.textSecondary),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.canvas,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        iconTheme: const IconThemeData(color: AppColors.textPrimary),
        titleTextStyle: interStyle(
          color: AppColors.textPrimary,
          fontSize: 20,
          fontWeight: FontWeight.w600,
        ),
      ),
      navigationBarTheme: navigationBarTheme(primaryColor),
      navigationRailTheme: navigationRailTheme(primaryColor),
      cardTheme: CardThemeData(
        color: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: AppColors.border, width: 1),
        ),
        margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surfaceElevated,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Color(0xFF2B2B36)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Color(0xFF2B2B36)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: primaryColor, width: 1.8),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppColors.danger, width: 1),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        labelStyle: const TextStyle(color: AppColors.textSecondary),
        hintStyle: const TextStyle(color: AppColors.textMuted),
        prefixIconColor: AppColors.textSecondary,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryColor,
          foregroundColor: Colors.white,
          elevation: 6,
          shadowColor: primaryColor.withValues(alpha: 0.45),
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 28),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: interStyle(fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: 0.3),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.primaryLight,
          textStyle: interStyle(fontWeight: FontWeight.w600),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primaryColor,
        foregroundColor: Colors.white,
        elevation: 6,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppColors.surfaceHighlight,
        contentTextStyle: const TextStyle(color: AppColors.textPrimary, fontSize: 13.5),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: AppColors.borderStrong),
        ),
        behavior: SnackBarBehavior.floating,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.surfaceElevated,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: AppColors.border),
        ),
      ),
    );
  }
}
