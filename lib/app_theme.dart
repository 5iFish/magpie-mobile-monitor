import 'package:material_ui/material_ui.dart';

abstract final class AppColors {
  static const canvas = Color(0xFFF4F4F7);
  static const paper = Color(0xFFFFFFFF);
  static const ink = Color(0xFF232329);
  static const secondary = Color(0xFF73737D);
  static const quiet = Color(0xFF9797A0);
  static const line = Color(0xFFE4E4EA);
  static const violet = Color(0xFF635BEE);
  static const violetWash = Color(0xFFF0EFFF);
  static const green = Color(0xFF24835F);
  static const amber = Color(0xFFA36C12);
  static const red = Color(0xFFB94D4D);
  static const darkCanvas = Color(0xFF19191C);
  static const darkPaper = Color(0xFF242428);
}

ThemeData buildMagpieTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final colors = ColorScheme.fromSeed(
    seedColor: AppColors.violet,
    brightness: brightness,
    surface: dark ? AppColors.darkPaper : AppColors.paper,
  );
  final text = ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    scaffoldBackgroundColor: dark ? AppColors.darkCanvas : AppColors.canvas,
    fontFamily: null,
  ).textTheme;
  return ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    scaffoldBackgroundColor: dark ? AppColors.darkCanvas : AppColors.canvas,
    textTheme: text.copyWith(
      titleLarge: text.titleLarge?.copyWith(
        fontSize: 24,
        fontWeight: FontWeight.w500,
        height: 1.2,
      ),
      headlineMedium: text.headlineMedium?.copyWith(
        fontSize: 30,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.3,
        height: 1.1,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
      titleMedium: text.titleMedium?.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w500,
        height: 1.3,
      ),
      bodyMedium: text.bodyMedium?.copyWith(fontSize: 14, height: 1.45),
      bodySmall: text.bodySmall?.copyWith(
        fontSize: 12,
        height: 1.4,
        color: dark ? const Color(0xFFB8B8C0) : AppColors.secondary,
      ),
    ),
    dividerColor: dark ? const Color(0xFF39393E) : AppColors.line,
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: dark ? AppColors.darkPaper : AppColors.paper,
      indicatorColor: dark ? const Color(0xFF393650) : AppColors.violetWash,
      labelTextStyle: const WidgetStatePropertyAll(
        TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
      ),
      elevation: 0,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? const Color(0xFF2C2C31) : const Color(0xFFF8F8FA),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.violet, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    ),
    cardTheme: CardThemeData(
      color: dark ? AppColors.darkPaper : AppColors.paper,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      margin: EdgeInsets.zero,
    ),
  );
}
