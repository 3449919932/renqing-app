import 'package:material_ui/material_ui.dart';

class AppColors {
  static const Color bg = Color(0xFFFBF7EF);
  static const Color card = Color(0xFFFFFDF9);
  static const Color border = Color(0xFFECE1D1);
  static const Color borderStrong = Color(0xFFE4D7C4);
  static const Color ink = Color(0xFF241F1A);
  static const Color inkSub = Color(0xFF8E8375);
  static const Color inkMuted = Color(0xFF9C9184);

  static const Color red = Color(0xFFB3261E);
  static const Color redLight = Color(0xFFD54B3D);
  static const Color redDark = Color(0xFFA91F17);
  static const Color redSoft = Color(0xFFFBE9E6);

  static const Color green = Color(0xFF21674A);
  static const Color greenLight = Color(0xFF3E9873);
  static const Color greenDark = Color(0xFF20684B);
  static const Color greenSoft = Color(0xFFE7F3EC);

  static const Color amber = Color(0xFF9A6210);
  static const Color amberSoft = Color(0xFFFFF1D9);
}

ThemeData buildAppTheme() {
  final base = ThemeData(
    useMaterial3: true,
    scaffoldBackgroundColor: AppColors.bg,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.red,
      brightness: Brightness.light,
      surface: AppColors.card,
    ),
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(
      bodyColor: AppColors.ink,
      displayColor: AppColors.ink,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      hintStyle: const TextStyle(color: AppColors.inkMuted, fontSize: 16),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.red, width: 1.6),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.ink,
      contentTextStyle: TextStyle(
        color: Colors.white,
        fontSize: 16,
        height: 1.4,
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
  );
}
