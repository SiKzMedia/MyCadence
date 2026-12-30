import 'package:material_ui/material_ui.dart';

import '../../core/app_theme.dart';

/// MyCadence's compact record-groove mark.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 30});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _BrandMarkPainter(
          accent: AppColors.accent,
          ink: AppColors.accentInk,
        ),
      ),
    );
  }
}

class _BrandMarkPainter extends CustomPainter {
  const _BrandMarkPainter({required this.accent, required this.ink});

  final Color accent;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, w, h),
      Radius.circular(w * 0.3),
    );
    canvas.drawRRect(rect, Paint()..color = accent);

    final center = Offset(w * 0.5, h * 0.5);
    canvas.drawCircle(
      center,
      w * 0.28,
      Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.085,
    );
    canvas.drawCircle(
      center,
      w * 0.155,
      Paint()
        ..color = ink.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.065,
    );
    canvas.drawCircle(center, w * 0.065, Paint()..color = ink);

    // A small diagonal cut gives the mark a record-groove rhythm.
    final cut = Path()
      ..moveTo(w * 0.66, h * 0.66)
      ..lineTo(w * 0.84, h * 0.84);
    canvas.drawPath(
      cut,
      Paint()
        ..color = accent
        ..strokeWidth = w * 0.11
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _BrandMarkPainter oldDelegate) {
    return oldDelegate.accent != accent || oldDelegate.ink != ink;
  }
}
