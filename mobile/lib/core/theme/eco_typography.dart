import 'package:ecotrack_mobile/core/theme/eco_colors.dart';
import 'package:material_ui/material_ui.dart';

abstract final class const EcoTypography._() {
  static const String fontFamily = 'Onest';
  static const List<FontFeature> _tabularFeatures = [
    FontFeature.tabularFigures(),
  ];

  static const TextStyle displayHero = TextStyle(
    fontFamily: fontFamily,
    fontSize: 30,
    fontWeight: .w700,
    height: 36 / 30,
    letterSpacing: -0.6,
    color: EcoColors.inkPrimary,
    fontFeatures: _tabularFeatures,
  );

  static const TextStyle headline = TextStyle(
    fontFamily: fontFamily,
    fontSize: 22,
    fontWeight: .w700,
    height: 28 / 22,
    letterSpacing: -0.33,
    color: EcoColors.inkPrimary,
    fontFeatures: _tabularFeatures,
  );

  static const TextStyle sectionTitle = TextStyle(
    fontFamily: fontFamily,
    fontSize: 17,
    fontWeight: .w600,
    height: 22 / 17,
    letterSpacing: -0.17,
    color: EcoColors.inkPrimary,
    fontFeatures: _tabularFeatures,
  );

  static const TextStyle body = TextStyle(
    fontFamily: fontFamily,
    fontSize: 15,
    fontWeight: .w400,
    height: 21 / 15,
    color: EcoColors.inkPrimary,
    fontFeatures: _tabularFeatures,
  );

  static const TextStyle bodyStrong = TextStyle(
    fontFamily: fontFamily,
    fontSize: 15,
    fontWeight: .w500,
    height: 21 / 15,
    color: EcoColors.inkPrimary,
    fontFeatures: _tabularFeatures,
  );

  static const TextStyle caption = TextStyle(
    fontFamily: fontFamily,
    fontSize: 13,
    fontWeight: .w400,
    height: 18 / 13,
    color: EcoColors.inkSecondary,
    fontFeatures: _tabularFeatures,
  );

  static const TextStyle micro = TextStyle(
    fontFamily: fontFamily,
    fontSize: 11,
    fontWeight: .w600,
    height: 14 / 11,
    letterSpacing: 0.11,
    color: EcoColors.inkSecondary,
    fontFeatures: _tabularFeatures,
  );

  // Compatibility token getters mapped to the canonical Onest scale
  static const TextStyle headlineLarge = headline;
  static const TextStyle titleMedium = sectionTitle;
  static const TextStyle bodyLarge = bodyStrong;
  static const TextStyle bodyMedium = body;
  static const TextStyle labelSmall = caption;

  static const TextStyle tabularMetric = TextStyle(
    fontFamily: fontFamily,
    fontSize: 22,
    fontWeight: .w700,
    height: 28 / 22,
    letterSpacing: -0.33,
    color: EcoColors.inkPrimary,
    fontFeatures: _tabularFeatures,
  );

  static const TextTheme textTheme = TextTheme(
    displaySmall: displayHero,
    headlineLarge: headline,
    titleMedium: sectionTitle,
    bodyLarge: bodyStrong,
    bodyMedium: body,
    bodySmall: caption,
    labelSmall: micro,
  );
}
