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

@immutable
class MagpieColors extends ThemeExtension<MagpieColors> {
  const MagpieColors({
    required this.ink,
    required this.secondary,
    required this.quiet,
    required this.line,
    required this.violet,
    required this.violetWash,
    required this.green,
    required this.amber,
    required this.red,
  });

  static const light = MagpieColors(
    ink: AppColors.ink,
    secondary: AppColors.secondary,
    quiet: AppColors.quiet,
    line: AppColors.line,
    violet: AppColors.violet,
    violetWash: AppColors.violetWash,
    green: AppColors.green,
    amber: AppColors.amber,
    red: AppColors.red,
  );

  // Dark tokens aligned with official Magpie's dark palette (>= 4.5:1 on #19191C / #242428).
  static const dark = MagpieColors(
    ink: Color(0xFFEDEDF1),
    secondary: Color(0xFFB9B9C1),
    quiet: Color(0xFF9C9CA6),
    line: Color(0xFF39393E),
    violet: Color(0xFFA5B4FC),
    violetWash: Color(0xFF2B2C47),
    green: Color(0xFF6FD99B),
    amber: Color(0xFFF2B544),
    red: Color(0xFFF28B82),
  );

  final Color ink;
  final Color secondary;
  final Color quiet;
  final Color line;
  final Color violet;
  final Color violetWash;
  final Color green;
  final Color amber;
  final Color red;

  static MagpieColors of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<MagpieColors>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  @override
  MagpieColors copyWith({
    Color? ink,
    Color? secondary,
    Color? quiet,
    Color? line,
    Color? violet,
    Color? violetWash,
    Color? green,
    Color? amber,
    Color? red,
  }) => MagpieColors(
    ink: ink ?? this.ink,
    secondary: secondary ?? this.secondary,
    quiet: quiet ?? this.quiet,
    line: line ?? this.line,
    violet: violet ?? this.violet,
    violetWash: violetWash ?? this.violetWash,
    green: green ?? this.green,
    amber: amber ?? this.amber,
    red: red ?? this.red,
  );

  @override
  MagpieColors lerp(covariant ThemeExtension<MagpieColors>? other, double t) {
    if (other is! MagpieColors) return this;
    return MagpieColors(
      ink: Color.lerp(ink, other.ink, t) ?? ink,
      secondary: Color.lerp(secondary, other.secondary, t) ?? secondary,
      quiet: Color.lerp(quiet, other.quiet, t) ?? quiet,
      line: Color.lerp(line, other.line, t) ?? line,
      violet: Color.lerp(violet, other.violet, t) ?? violet,
      violetWash: Color.lerp(violetWash, other.violetWash, t) ?? violetWash,
      green: Color.lerp(green, other.green, t) ?? green,
      amber: Color.lerp(amber, other.amber, t) ?? amber,
      red: Color.lerp(red, other.red, t) ?? red,
    );
  }
}

ThemeData buildMagpieTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final palette = dark ? MagpieColors.dark : MagpieColors.light;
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
    extensions: [palette],
    scaffoldBackgroundColor: dark ? AppColors.darkCanvas : AppColors.canvas,
    appBarTheme: AppBarTheme(
      backgroundColor: dark ? AppColors.darkCanvas : AppColors.canvas,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
    ),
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
        color: palette.secondary,
      ),
    ),
    dividerColor: palette.line,
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: dark ? AppColors.darkPaper : AppColors.paper,
      indicatorColor: palette.violetWash,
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
        borderSide: BorderSide(color: palette.violet, width: 1.5),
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
