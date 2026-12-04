import 'package:animations/animations.dart';
import 'package:ecotrack_mobile/core/theme/eco_colors.dart';
import 'package:ecotrack_mobile/core/theme/eco_typography.dart';
import 'package:material_ui/material_ui.dart';

abstract final class const EcoTheme._() {
  static const Duration motionDuration = Duration(milliseconds: 220);
  static const Curve motionCurve = Curves.easeOutCubic;

  static final ThemeData lightTheme = themeForStage(EcoStage.stage0);

  static ThemeData themeForStage(EcoStage stage) => ThemeData(
    fontFamily: EcoTypography.fontFamily,
    textTheme: EcoTypography.textTheme,
    colorScheme: ColorScheme.light(
      primary: stage.primary,
      secondary: EcoColors.inkSecondary,
      surface: EcoColors.canvas,
      surfaceContainerHighest: EcoColors.surfacePrimary,
      surfaceContainerLow: EcoColors.surfaceMuted,
      outline: EcoColors.borderHairline,
      error: EcoColors.error,
      onSurface: EcoColors.inkPrimary,
    ),
    scaffoldBackgroundColor: EcoColors.canvas,
    canvasColor: EcoColors.canvas,
    appBarTheme: const AppBarTheme(
      backgroundColor: EcoColors.canvas,
      foregroundColor: EcoColors.inkPrimary,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      titleTextStyle: EcoTypography.headline,
    ),
    cardTheme: const CardThemeData(
      color: EcoColors.surfacePrimary,
      elevation: 0,
      margin: .zero,
      shape: RoundedRectangleBorder(
        borderRadius: .all(.circular(16)),
        side: BorderSide(color: EcoColors.borderHairline),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: EcoColors.surfacePrimary,
      surfaceTintColor: EcoColors.surfacePrimary,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: .vertical(top: .circular(24)),
      ),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: EcoColors.surfacePrimary,
      surfaceTintColor: EcoColors.surfacePrimary,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: .all(.circular(24))),
    ),
    dividerTheme: const DividerThemeData(
      color: EcoColors.borderHairline,
      thickness: 1,
      space: 1,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return EcoColors.surfacePrimary;
        }
        return EcoColors.surfacePrimary;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return stage.primary;
        }
        return EcoColors.inkTertiary;
      }),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: stage.primary,
      inactiveTrackColor: EcoColors.inkTertiary.withValues(alpha: 0.45),
      thumbColor: stage.primary,
      overlayColor: stage.primary.withValues(alpha: 0.14),
    ),
    chipTheme: ChipThemeData(
      showCheckmark: false,
      backgroundColor: EcoColors.surfacePrimary,
      selectedColor: EcoColors.inkPrimary,
      disabledColor: EcoColors.surfaceMuted,
      side: const BorderSide(color: EcoColors.borderHairline),
      shape: const StadiumBorder(),
      labelStyle: EcoTypography.caption.copyWith(
        color: EcoColors.inkPrimary,
        fontWeight: .w500,
      ),
      secondaryLabelStyle: EcoTypography.caption.copyWith(
        color: EcoColors.surfacePrimary,
        fontWeight: .w600,
      ),
      padding: const .symmetric(horizontal: 12, vertical: 8),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: EcoColors.inkPrimary,
        foregroundColor: EcoColors.surfacePrimary,
        disabledBackgroundColor: EcoColors.surfaceMuted,
        disabledForegroundColor: EcoColors.inkTertiary,
        elevation: 0,
        minimumSize: const Size(48, 48),
        shape: const StadiumBorder(),
        textStyle: EcoTypography.bodyStrong,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        backgroundColor: EcoColors.surfacePrimary,
        foregroundColor: EcoColors.inkPrimary,
        disabledForegroundColor: EcoColors.inkTertiary,
        side: const BorderSide(color: EcoColors.borderHairline),
        minimumSize: const Size(48, 48),
        shape: const StadiumBorder(),
        textStyle: EcoTypography.bodyStrong,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: EcoColors.inkPrimary,
        minimumSize: const Size(48, 48),
        textStyle: EcoTypography.bodyStrong,
      ),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: EcoColors.surfaceMuted,
      contentPadding: .symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: .all(.circular(12)),
        borderSide: BorderSide(color: EcoColors.borderHairline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: .all(.circular(12)),
        borderSide: BorderSide(color: EcoColors.borderHairline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: .all(.circular(12)),
        borderSide: BorderSide(color: EcoColors.inkPrimary, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: .all(.circular(12)),
        borderSide: BorderSide(color: EcoColors.error, width: 1.5),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: .all(.circular(12)),
        borderSide: BorderSide(color: EcoColors.error, width: 1.5),
      ),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: SharedAxisPageTransitionsBuilder(
          transitionType: SharedAxisTransitionType.horizontal,
          fillColor: EcoColors.canvas,
        ),
        TargetPlatform.iOS: SharedAxisPageTransitionsBuilder(
          transitionType: SharedAxisTransitionType.horizontal,
          fillColor: EcoColors.canvas,
        ),
      },
    ),
    extensions: [EcoStageTheme(stage)],
  );
}
