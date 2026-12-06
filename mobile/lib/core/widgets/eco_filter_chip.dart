import 'package:ecotrack_mobile/core/theme/eco_colors.dart';
import 'package:ecotrack_mobile/core/theme/eco_theme.dart';
import 'package:ecotrack_mobile/core/theme/eco_typography.dart';
import 'package:material_ui/material_ui.dart';

final class const EcoFilterChip({
  required final String label,
  required final bool selected,
  required final VoidCallback onTap,
  final Color? selectedColor,
  final IconData? leadingIcon,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final activeBg = selectedColor ?? EcoColors.inkPrimary;
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final duration = disableAnimations
        ? Duration.zero
        : EcoTheme.motionDuration;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              borderRadius: const .all(.circular(999)),
              child: AnimatedContainer(
                duration: duration,
                curve: EcoTheme.motionCurve,
                padding: const .symmetric(horizontal: 14, vertical: 9),
                decoration: BoxDecoration(
                  color: selected ? activeBg : EcoColors.surfacePrimary,
                  borderRadius: const .all(.circular(999)),
                  border: .fromBorderSide(
                    BorderSide(
                      color: selected ? activeBg : EcoColors.borderHairline,
                    ),
                  ),
                ),
                child: Row(
                  mainAxisSize: .min,
                  children: [
                    if (leadingIcon case final icon?) ...[
                      Icon(
                        icon,
                        size: 16,
                        color: selected
                            ? EcoColors.surfacePrimary
                            : EcoColors.inkSecondary,
                      ),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      label,
                      maxLines: 1,
                      overflow: .ellipsis,
                      style: EcoTypography.caption.copyWith(
                        color: selected
                            ? EcoColors.surfacePrimary
                            : EcoColors.inkPrimary,
                        fontWeight: selected ? .w600 : .w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
