import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

/// Vector brand mark combining a protective location-shield silhouette with a
/// botanical leaf vein, rendered using [AppColors] tokens.
class EnviroWatchLogo extends StatelessWidget {
  const EnviroWatchLogo({super.key, this.size = 56});

  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Semantics(
      label: 'EnviroWatch logo',
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _EnviroWatchLogoPainter(colors: colors),
        ),
      ),
    );
  }
}

class _EnviroWatchLogoPainter extends CustomPainter {
  const _EnviroWatchLogoPainter({required this.colors});

  final AppColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Rounded shield / location-pin silhouette on a 56x56 normalized grid.
    final shieldPath = Path()
      ..moveTo(w * 0.50, h * 0.08)
      ..cubicTo(w * 0.72, h * 0.08, w * 0.86, h * 0.16, w * 0.86, h * 0.36)
      ..cubicTo(w * 0.86, h * 0.62, w * 0.66, h * 0.82, w * 0.53, h * 0.91)
      ..quadraticBezierTo(w * 0.50, h * 0.93, w * 0.47, h * 0.91)
      ..cubicTo(w * 0.34, h * 0.82, w * 0.14, h * 0.62, w * 0.14, h * 0.36)
      ..cubicTo(w * 0.14, h * 0.16, w * 0.28, h * 0.08, w * 0.50, h * 0.08)
      ..close();

    final shieldFill = Paint()
      ..color = colors.secondaryFill
      ..style = PaintingStyle.fill;

    final shieldStroke = Paint()
      ..color = colors.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.036
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;

    canvas.drawPath(shieldPath, shieldFill);
    canvas.drawPath(shieldPath, shieldStroke);

    // Botanical leaf silhouette centered inside the shield.
    final leafPath = Path()
      ..moveTo(w * 0.50, h * 0.24)
      ..cubicTo(w * 0.67, h * 0.32, w * 0.69, h * 0.52, w * 0.50, h * 0.66)
      ..cubicTo(w * 0.31, h * 0.52, w * 0.33, h * 0.32, w * 0.50, h * 0.24)
      ..close();

    final leafFill = Paint()
      ..color = colors.primaryAccent
      ..style = PaintingStyle.fill;

    canvas.drawPath(leafPath, leafFill);

    // Crisp central stem and two subtle lateral veins.
    final veinPaint = Paint()
      ..color = colors.secondaryFill
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.030
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final veins = Path()
      // Main stem extending slightly below the leaf base.
      ..moveTo(w * 0.50, h * 0.33)
      ..lineTo(w * 0.50, h * 0.72)
      // Left lateral vein.
      ..moveTo(w * 0.50, h * 0.48)
      ..lineTo(w * 0.41, h * 0.40)
      // Right lateral vein.
      ..moveTo(w * 0.50, h * 0.54)
      ..lineTo(w * 0.59, h * 0.46);

    canvas.drawPath(veins, veinPaint);
  }

  @override
  bool shouldRepaint(covariant _EnviroWatchLogoPainter oldDelegate) {
    return oldDelegate.colors != colors;
  }
}
