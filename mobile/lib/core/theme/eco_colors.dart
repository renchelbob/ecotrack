import 'package:material_ui/material_ui.dart';

enum EcoStage({
  required final int minLifetimeCo2Grams,
  required final String titleRu,
  required final Color primary,
  required final Color softTint,
  required final Color chartFill,
}) {
  stage0(
    minLifetimeCo2Grams: 0,
    titleRu: 'Старт',
    primary: Color(0xFF4F6D5A),
    softTint: Color(0xFFEDF2EE),
    chartFill: Color(0xFF648270),
  ),
  stage1(
    minLifetimeCo2Grams: 2000,
    titleRu: 'Росток',
    primary: Color(0xFF357A52),
    softTint: Color(0xFFE6F2EA),
    chartFill: Color(0xFF499468),
  ),
  stage2(
    minLifetimeCo2Grams: 10000,
    titleRu: 'Луг',
    primary: Color(0xFF227D49),
    softTint: Color(0xFFE0F2E6),
    chartFill: Color(0xFF349B5F),
  ),
  stage3(
    minLifetimeCo2Grams: 25000,
    titleRu: 'Лес',
    primary: Color(0xFF157A3E),
    softTint: Color(0xFFD8F0E1),
    chartFill: Color(0xFF259B54),
  ),
  stage4(
    minLifetimeCo2Grams: 50000,
    titleRu: 'Хранитель',
    primary: Color(0xFF0E6B38),
    softTint: Color(0xFFD2EEDF),
    chartFill: Color(0xFF28A75A),
  );

  static EcoStage fromLifetimeCo2Grams(int grams) {
    if (grams >= stage4.minLifetimeCo2Grams) {
      return stage4;
    }
    if (grams >= stage3.minLifetimeCo2Grams) {
      return stage3;
    }
    if (grams >= stage2.minLifetimeCo2Grams) {
      return stage2;
    }
    if (grams >= stage1.minLifetimeCo2Grams) {
      return stage1;
    }
    return stage0;
  }

  Color heroBackdropForDailyProgress(double dailyProgress) {
    final t = dailyProgress.isFinite ? dailyProgress.clamp(0.0, 1.0) : 0.0;
    return Color.lerp(EcoColors.canvas, softTint, t) ?? softTint;
  }

  Color barColorForDailyProgress(double dailyProgress) {
    final t = dailyProgress.isFinite ? dailyProgress.clamp(0.0, 1.0) : 0.0;
    return Color.lerp(EcoColors.surfaceMuted, primary, 0.25 + 0.75 * t) ??
        primary;
  }
}

final class const EcoStageTheme(final EcoStage stage)
    extends ThemeExtension<EcoStageTheme> {
  static EcoStage stageOf(BuildContext context) =>
      Theme.of(context).extension<EcoStageTheme>()?.stage ?? EcoStage.stage0;

  @override
  EcoStageTheme copyWith({EcoStage? stage}) =>
      EcoStageTheme(stage ?? this.stage);

  @override
  EcoStageTheme lerp(covariant ThemeExtension<EcoStageTheme>? other, double t) {
    if (other is! EcoStageTheme) {
      return this;
    }
    return t < 0.5 ? this : other;
  }
}

abstract final class const EcoColors._() {
  // Base Humanist Functional Flat neutrals
  static const Color canvas = Color(0xFFF7F6F2);
  static const Color surfacePrimary = Color(0xFFFFFFFF);
  static const Color surfaceMuted = Color(0xFFEFEDE6);
  static const Color surfacePlaceholder = Color(0xFFF3F1EA);
  static const Color borderHairline = Color(0xFFE3E0D7);

  // Typography ink hierarchy (>= 4.5:1 WCAG AA for primary & secondary)
  static const Color inkPrimary = Color(0xFF161A17);
  static const Color inkSecondary = Color(0xFF5F6660);
  static const Color inkTertiary = Color(0xFF8A918B);

  // Semantic status tokens
  static const Color error = Color(0xFFC83E37);
  static const Color errorTint = Color(0xFFFCECEB);
  static const Color warning = Color(0xFFB87314);
  static const Color warningTint = Color(0xFFFDF3E3);
  static const Color info = Color(0xFF2B6CB0);
  static const Color infoTint = Color(0xFFEAF2FA);

  // Transport replacement chart & route segment palette
  static const Color transportBus = info;
  static const Color transportRail = inkSecondary;
  static const Color transportEvBike = warning;
  static const Color transportPersonalCar = inkPrimary;
  static const Color transportAverageCar = error;
  static const Color transportAutoDefault = Color(0xFF9AA39C);

  // Semantic aliases referencing flat neutral tokens (no #D9D9D9 wireframe gray)
  static const Color surfaceCard = surfacePrimary;
  static const Color surfaceSubtle = surfaceMuted;
  static const Color borderMuted = borderHairline;
  static const Color fillDisabled = Color(0xFFD6D3C9);
}
