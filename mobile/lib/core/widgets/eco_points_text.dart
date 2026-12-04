import 'package:ecotrack_mobile/core/theme/eco_typography.dart';
import 'package:ecotrack_mobile/core/utils/eco_formatters.dart';
import 'package:ecotrack_mobile/core/widgets/eco_point_glyph.dart';
import 'package:material_ui/material_ui.dart';

final class const EcoPointsText({
  required final int amount,
  final bool signed = false,
  final bool showPlus = false,
  final String? prefix,
  final String? suffix,
  final TextStyle? style,
  final double glyphSize = 15,
  final Color? glyphColor,
  final double gap = 4,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final effectiveStyle = style ?? EcoTypography.bodyStrong;
    final formatted = signed
        ? EcoFormatters.formatSignedPoints(amount)
        : (showPlus
              ? '+${EcoFormatters.formatInt(amount)}'
              : EcoFormatters.formatInt(amount));
    final label = '${prefix ?? ''}$formatted';
    return Row(
      mainAxisSize: .min,
      children: [
        Flexible(
          child: Text(
            label,
            style: effectiveStyle,
            maxLines: 1,
            overflow: .ellipsis,
          ),
        ),
        SizedBox(width: gap),
        EcoPointGlyph(size: glyphSize, color: glyphColor),
        if (suffix case final suffixText? when suffixText.isNotEmpty) ...[
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              suffixText,
              style: effectiveStyle,
              maxLines: 1,
              overflow: .ellipsis,
            ),
          ),
        ],
      ],
    );
  }
}
