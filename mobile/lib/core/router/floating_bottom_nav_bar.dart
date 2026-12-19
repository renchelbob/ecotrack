import 'package:ecotrack_mobile/core/theme/eco_colors.dart';
import 'package:ecotrack_mobile/core/theme/eco_theme.dart';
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
    return SafeArea(
      top: false,
      child: Padding(
        padding: const .fromLTRB(20, 0, 20, 14),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            color: EcoColors.surfacePrimary,
            borderRadius: .all(.circular(30)),
            border: Border.fromBorderSide(
              BorderSide(color: EcoColors.borderHairline),
            ),
            boxShadow: [
              BoxShadow(
                color: Color(0x14161A17),
                blurRadius: 20,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: const .all(.circular(30)),
            child: Material(
              type: .transparency,
              child: SizedBox(
                height: 60,
                child: Padding(
                  padding: const .symmetric(horizontal: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: _NavBarItem(
                          label: 'Статистика',
                          inactiveIcon: PhosphorIconsRegular.chartBar,
                          activeIcon: PhosphorIconsFill.chartBar,
                          isActive: currentIndex == 0,
                          activeColor: stage.primary,
                          activeTint: stage.softTint,
                          onTap: () => onTap(0),
                        ),
                      ),
                      Expanded(
                        child: _NavBarItem(
                          label: 'Карта',
                          inactiveIcon: PhosphorIconsRegular.mapPin,
                          activeIcon: PhosphorIconsFill.mapPin,
                          isActive: currentIndex == 1,
                          activeColor: stage.primary,
                          activeTint: stage.softTint,
                          onTap: () => onTap(1),
                        ),
                      ),
                      Expanded(
                        child: _NavBarItem(
                          label: 'Главная',
                          inactiveIcon: PhosphorIconsRegular.house,
                          activeIcon: PhosphorIconsFill.house,
                          isActive: currentIndex == 2,
                          activeColor: stage.primary,
                          activeTint: stage.softTint,
                          onTap: () => onTap(2),
                        ),
                      ),
                      Expanded(
                        child: _NavBarItem(
                          label: 'Магазин',
                          inactiveIcon: PhosphorIconsRegular.shoppingBag,
                          activeIcon: PhosphorIconsFill.shoppingBag,
                          isActive: currentIndex == 3,
                          activeColor: stage.primary,
                          activeTint: stage.softTint,
                          onTap: () => onTap(3),
                        ),
                      ),
                      Expanded(
                        child: _NavBarItem(
                          label: 'Профиль',
                          inactiveIcon: PhosphorIconsRegular.user,
                          activeIcon: PhosphorIconsFill.user,
                          isActive: currentIndex == 4,
                          activeColor: stage.primary,
                          activeTint: stage.softTint,
                          onTap: () => onTap(4),
                        ),
                      ),
                    ],
                  ),
                ),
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
  required final bool isActive,
  required final Color activeColor,
  required final Color activeTint,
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
      label: label,
      selected: isActive,
      button: true,
      child: Tooltip(
        message: label,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: Center(
              child: AnimatedContainer(
                duration: duration,
                curve: EcoTheme.motionCurve,
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: isActive ? activeTint : Colors.transparent,
                  shape: .circle,
                ),
                child: Icon(
                  isActive ? activeIcon : inactiveIcon,
                  size: 24,
                  color: isActive ? activeColor : EcoColors.inkSecondary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
