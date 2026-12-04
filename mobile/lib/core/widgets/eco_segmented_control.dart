import 'package:ecotrack_mobile/core/theme/eco_colors.dart';
import 'package:ecotrack_mobile/core/theme/eco_theme.dart';
import 'package:ecotrack_mobile/core/theme/eco_typography.dart';
import 'package:material_ui/material_ui.dart';

final class const EcoSegmentOption<T>({
  required final T value,
  required final String label,
});

final class const EcoSegmentedControl<T>({
  required final List<EcoSegmentOption<T>> options,
  required final T selected,
  required final ValueChanged<T> onChanged,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final selectedIndex = options.indexWhere((o) => o.value == selected);
    final safeIndex = selectedIndex >= 0 ? selectedIndex : 0;
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final animDuration = disableAnimations
        ? Duration.zero
        : EcoTheme.motionDuration;

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Center(
        heightFactor: 1,
        child: Container(
          height: 44,
          padding: const .all(4),
          decoration: const BoxDecoration(
            color: EcoColors.surfaceMuted,
            borderRadius: .all(.circular(12)),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final count = options.isEmpty ? 1 : options.length;
              final segmentWidth = constraints.maxWidth / count;
              return Stack(
                children: [
                  AnimatedPositioned(
                    duration: animDuration,
                    curve: EcoTheme.motionCurve,
                    left: segmentWidth * safeIndex,
                    top: 0,
                    bottom: 0,
                    width: segmentWidth,
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        color: EcoColors.inkPrimary,
                        borderRadius: .all(.circular(8)),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (final option in options)
                        Expanded(
                          child: Semantics(
                            button: true,
                            selected: option.value == selected,
                            label: option.label,
                            child: GestureDetector(
                              behavior: .opaque,
                              onTap: () => onChanged(option.value),
                              child: Center(
                                child: Padding(
                                  padding: const .symmetric(horizontal: 6),
                                  child: AnimatedDefaultTextStyle(
                                    duration: animDuration,
                                    curve: EcoTheme.motionCurve,
                                    style: EcoTypography.caption.copyWith(
                                      color: option.value == selected
                                          ? EcoColors.surfacePrimary
                                          : EcoColors.inkSecondary,
                                      fontWeight: option.value == selected
                                          ? .w600
                                          : .w500,
                                    ),
                                    child: Text(
                                      option.label,
                                      maxLines: 1,
                                      overflow: .ellipsis,
                                      textAlign: .center,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
