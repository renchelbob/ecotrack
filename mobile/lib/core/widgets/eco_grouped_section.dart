import 'package:ecotrack_mobile/core/theme/eco_colors.dart';
import 'package:material_ui/material_ui.dart';

final class const EcoGroupedSection({
  required final List<Widget> children,
  final EdgeInsetsGeometry? padding,
  final double dividerIndent = 16,
  final bool showDividers = true,
  final BorderRadius borderRadius = const .all(.circular(16)),
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final visible = children;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: EcoColors.surfacePrimary,
        borderRadius: borderRadius,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: Padding(
          padding: padding ?? .zero,
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            children: [
              for (var i = 0; i < visible.length; i++) ...[
                visible[i],
                if (showDividers && i < visible.length - 1)
                  Divider(
                    height: 1,
                    thickness: 1,
                    indent: dividerIndent,
                    endIndent: 0,
                    color: EcoColors.borderHairline,
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
