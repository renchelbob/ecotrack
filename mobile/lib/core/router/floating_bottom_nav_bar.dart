import 'package:ecotrack_mobile/core/theme/eco_colors.dart';
import 'package:ecotrack_mobile/core/theme/eco_theme.dart';
import 'package:ecotrack_mobile/core/theme/eco_typography.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

final class const FloatingBottomNavBar({
  required final int currentIndex,
  required final ValueChanged<int> onTap,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: EcoColors.surfacePrimary,
        border: Border(top: BorderSide(color: EcoColors.borderHairline)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 70,
          child: Padding(
            padding: const .symmetric(horizontal: 4, vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: _NavBarItem(
                    label: 'Статистика',
                    inactiveIcon: PhosphorIconsRegular.chartBar,
                    activeIcon: PhosphorIconsFill.chartBar,
                    isSelected: currentIndex == 0,
                    activeColor: stage.primary,
                    onTap: () => onTap(0),
                  ),
                ),
                Expanded(
                  child: _NavBarItem(
                    label: 'Карта',
                    inactiveIcon: PhosphorIconsRegular.mapPin,
                    activeIcon: PhosphorIconsFill.mapPin,
                    isSelected: currentIndex == 1,
                    activeColor: stage.primary,
                    onTap: () => onTap(1),
                  ),
                ),
                Expanded(
                  child: _CenterHomeItem(
                    isSelected: currentIndex == 2,
                    stageColor: stage.primary,
                    onTap: () => onTap(2),
                  ),
                ),
                Expanded(
                  child: _NavBarItem(
                    label: 'Магазин',
                    inactiveIcon: PhosphorIconsRegular.shoppingBag,
                    activeIcon: PhosphorIconsFill.shoppingBag,
                    isSelected: currentIndex == 3,
                    activeColor: stage.primary,
                    onTap: () => onTap(3),
                  ),
                ),
                Expanded(
                  child: _NavBarItem(
                    label: 'Профиль',
                    inactiveIcon: PhosphorIconsRegular.user,
                    activeIcon: PhosphorIconsFill.user,
                    isSelected: currentIndex == 4,
                    activeColor: stage.primary,
                    onTap: () => onTap(4),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

final class const _CenterHomeItem({
  required final bool isSelected,
  required final Color stageColor,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final duration = disableAnimations
        ? Duration.zero
        : EcoTheme.motionDuration;

    return Semantics(
      button: true,
      selected: isSelected,
      label: 'Главная',
      child: Tooltip(
        message: 'Главная',
        child: InkWell(
          onTap: onTap,
          borderRadius: const .all(.circular(16)),
          child: Center(
            child: AnimatedContainer(
              duration: duration,
              curve: EcoTheme.motionCurve,
              width: 52,
              height: 52,
              decoration: BoxDecoration(color: stageColor, shape: .circle),
              child: Icon(
                isSelected
                    ? PhosphorIconsFill.house
                    : PhosphorIconsRegular.house,
                size: 24,
                color: EcoColors.surfacePrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final class const _NavBarItem({
  required final String label,
  required final IconData inactiveIcon,
  required final IconData activeIcon,
  required final bool isSelected,
  required final Color activeColor,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final color = isSelected ? activeColor : EcoColors.inkSecondary;
    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      child: Tooltip(
        message: label,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: InkWell(
            onTap: onTap,
            borderRadius: const .all(.circular(12)),
            child: Column(
              mainAxisAlignment: .center,
              mainAxisSize: .min,
              children: [
                Icon(
                  isSelected ? activeIcon : inactiveIcon,
                  size: 22,
                  color: color,
                ),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 1,
                  overflow: .ellipsis,
                  textAlign: .center,
                  style: EcoTypography.micro.copyWith(
                    color: color,
                    fontWeight: isSelected ? .w700 : .w500,
                    letterSpacing: 0,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
