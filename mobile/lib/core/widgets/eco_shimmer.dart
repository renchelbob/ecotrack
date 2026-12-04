import 'package:ecotrack_mobile/core/theme/eco_colors.dart';
import 'package:material_ui/material_ui.dart';

final class const EcoShimmerBox({
  final double? width,
  required final double height,
  final BorderRadius borderRadius = const .all(.circular(12)),
  super.key,
}) extends StatefulWidget {
  @override
  State<EcoShimmerBox> createState() => _EcoShimmerBoxState();
}

final class _EcoShimmerBoxState()
    extends State<EcoShimmerBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disableAnimations) {
      _controller
        ..stop()
        ..value = 0.0;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (context, _) {
      final color =
          Color.lerp(
            EcoColors.surfaceMuted,
            EcoColors.canvas,
            _controller.value,
          ) ??
          EcoColors.surfaceMuted;
      return SizedBox(
        width: widget.width,
        height: widget.height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: color,
            borderRadius: widget.borderRadius,
          ),
        ),
      );
    },
  );
}
