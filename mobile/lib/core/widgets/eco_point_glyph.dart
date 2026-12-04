import 'package:ecotrack_mobile/core/theme/eco_colors.dart';
import 'package:material_ui/material_ui.dart';

final class const EcoPointGlyph({
  final double size = 16,
  final Color? color,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final effectiveColor = color ?? EcoStageTheme.stageOf(context).primary;
    return Semantics(
      excludeSemantics: true,
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _EcoPointGlyphPainter(effectiveColor)),
      ),
    );
  }
}

final class _EcoPointGlyphPainter(final Color color) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w * 0.5;
    final cy = h * 0.5;
    final r = w * 0.44;

    // Outer hexagonal badge fill
    final hex = Path()
      ..moveTo(cx, cy - r)
      ..lineTo(cx + r * 0.866, cy - r * 0.5)
      ..lineTo(cx + r * 0.866, cy + r * 0.5)
      ..lineTo(cx, cy + r)
      ..lineTo(cx - r * 0.866, cy + r * 0.5)
      ..lineTo(cx - r * 0.866, cy - r * 0.5)
      ..close();
    canvas.drawPath(hex, Paint()..color = color);

    // Minimal crisp inner leaf vein cutout
    final leaf = Path()
      ..moveTo(cx - w * 0.16, cy + h * 0.14)
      ..quadraticBezierTo(
        cx - w * 0.18,
        cy - h * 0.16,
        cx + w * 0.18,
        cy - h * 0.18,
      )
      ..quadraticBezierTo(
        cx + w * 0.14,
        cy + h * 0.18,
        cx - w * 0.16,
        cy + h * 0.14,
      )
      ..close();
    canvas.drawPath(
      leaf,
      Paint()
        ..color = EcoColors.surfacePrimary
        ..style = .stroke
        ..strokeWidth = (w * 0.11).clamp(1.2, 2.2)
        ..strokeCap = .round
        ..strokeJoin = .round,
    );
  }

  @override
  bool shouldRepaint(covariant _EcoPointGlyphPainter oldDelegate) =>
      oldDelegate.color != color;
}
