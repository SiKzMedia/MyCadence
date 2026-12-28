import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/app_theme.dart';

/// Colours used by a generated cover and by ambient backgrounds.
class CoverPalette {
  const CoverPalette({required this.colors, required this.glow});

  final List<Color> colors;
  final Color glow;
}

class CoverTheme {
  const CoverTheme({required this.palette, required this.style});

  final CoverPalette palette;
  final int style;
}

const List<CoverPalette> _palettes = <CoverPalette>[
  CoverPalette(
    colors: <Color>[
      Color(0xFF0D2A45),
      Color(0xFF1A4C6E),
      Color(0xFFF2A65A),
      Color(0xFFF7EBDD),
      Color(0xFF2B8C95),
    ],
    glow: Color(0xFFF2A65A),
  ),
  CoverPalette(
    colors: <Color>[
      Color(0xFFF2E5CE),
      Color(0xFFE4D0AE),
      Color(0xFF18261F),
      Color(0xFFD8563A),
      Color(0xFF4B7A63),
    ],
    glow: Color(0xFFD8563A),
  ),
  CoverPalette(
    colors: <Color>[
      Color(0xFFB6533A),
      Color(0xFFD87A5C),
      Color(0xFFF5E4C9),
      Color(0xFF7C2F2A),
      Color(0xFFF2B77D),
    ],
    glow: Color(0xFFF2B77D),
  ),
  CoverPalette(
    colors: <Color>[
      Color(0xFFE9D0A4),
      Color(0xFFF3E0BF),
      Color(0xFF9D4B32),
      Color(0xFF4C2539),
      Color(0xFFDD8D4C),
    ],
    glow: Color(0xFFDD8D4C),
  ),
  CoverPalette(
    colors: <Color>[
      Color(0xFF153B8A),
      Color(0xFF1E5BB8),
      Color(0xFFF3E9D2),
      Color(0xFFF2827F),
      Color(0xFFC9F26A),
    ],
    glow: Color(0xFF4A8BE8),
  ),
  CoverPalette(
    colors: <Color>[
      Color(0xFF0F281F),
      Color(0xFF1B3D2E),
      Color(0xFFC9F26A),
      Color(0xFFF4B7A1),
      Color(0xFFF2E9D8),
    ],
    glow: Color(0xFFC9F26A),
  ),
  CoverPalette(
    colors: <Color>[
      Color(0xFF2A1733),
      Color(0xFF472555),
      Color(0xFFF0B7C6),
      Color(0xFFE9D8A6),
      Color(0xFF8B63B8),
    ],
    glow: Color(0xFFB07AD8),
  ),
  CoverPalette(
    colors: <Color>[
      Color(0xFF151515),
      Color(0xFF202622),
      Color(0xFFF2C14E),
      Color(0xFF5BC0BE),
      Color(0xFFEE6C4D),
    ],
    glow: Color(0xFFF2C14E),
  ),
];

int _stableHash(String value) {
  var hash = 0x811c9dc5;
  for (final code in value.codeUnits) {
    hash ^= code;
    hash = (hash * 0x01000193) & 0x7fffffff;
    hash ^= (hash >> 13);
  }
  return hash == 0 ? 17 : hash;
}

/// Deterministic palette and drawing style for a seed string.
CoverTheme coverThemeFor(String seed) {
  final hash = _stableHash(seed);
  return CoverTheme(
    palette: _palettes[hash % _palettes.length],
    style: (hash ~/ 11) % 8,
  );
}

/// Shows embedded cover art, remote artwork or a generated deterministic
/// artwork. Unless [adaptShape] is false, the clip follows the cover shape
/// selected in the settings.
class CoverArt extends StatelessWidget {
  const CoverArt({
    super.key,
    required this.seed,
    this.imagePath,
    this.imageUrl,
    this.borderRadius = const BorderRadius.all(Radius.circular(12)),
    this.adaptShape = true,
  });

  final String seed;
  final String? imagePath;

  /// Remote artwork such as a YouTube thumbnail.
  final String? imageUrl;
  final BorderRadius borderRadius;
  final bool adaptShape;

  @override
  Widget build(BuildContext context) {
    final fallback = _GeneratedCover(seed: seed);
    Widget child;
    final url = imageUrl;
    if (url != null && url.isNotEmpty) {
      child = Image.network(
        url,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => fallback,
        loadingBuilder: (context, image, progress) {
          if (progress == null) return image;
          return fallback;
        },
      );
    } else if (imagePath == null || imagePath!.isEmpty) {
      child = fallback;
    } else {
      child = Image.file(
        File(imagePath!),
        fit: BoxFit.cover,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => fallback,
      );
    }
    final radius = adaptShape
        ? AppLook.coverRadius(borderRadius)
        : borderRadius;
    return ClipRRect(borderRadius: radius, child: child);
  }
}

class _GeneratedCover extends StatelessWidget {
  const _GeneratedCover({required this.seed});

  final String seed;

  @override
  Widget build(BuildContext context) {
    final theme = coverThemeFor(seed);
    return RepaintBoundary(
      child: CustomPaint(
        painter: _CoverPainter(theme),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _CoverPainter extends CustomPainter {
  const _CoverPainter(this.theme);

  final CoverTheme theme;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.save();
    canvas.clipRect(rect);
    switch (theme.style) {
      case 0:
        _paintSun(canvas, size);
      case 1:
        _paintGroove(canvas, size);
      case 2:
        _paintArches(canvas, size);
      case 3:
        _paintDunes(canvas, size);
      case 4:
        _paintGrid(canvas, size);
      case 5:
        _paintBloom(canvas, size);
      case 6:
        _paintSplit(canvas, size);
      default:
        _paintBars(canvas, size);
    }
    canvas.restore();
  }

  Paint _fill(Color color) => Paint()..color = color;

  Paint _stroke(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round;

  void _background(
    Canvas canvas,
    Size size,
    Color a,
    Color b, {
    double angle = 1,
  }) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment(-1, -angle),
        end: Alignment(1, angle),
        colors: <Color>[a, b],
      ).createShader(rect);
    canvas.drawRect(rect, paint);
  }

  void _paintSun(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final c = theme.palette.colors;
    _background(canvas, size, c[0], c[1]);

    final center = Offset(w * 0.64, h * 0.37);
    final radius = w * 0.25;
    for (var ring = 1; ring <= 3; ring++) {
      canvas.drawCircle(
        center,
        radius * (1 + ring * 0.25),
        _stroke(c[3].withValues(alpha: 0.18), w * 0.008),
      );
    }
    canvas.drawCircle(center, radius, _fill(c[2]));
    canvas.drawCircle(
      Offset(w * 0.56, h * 0.31),
      radius * 0.24,
      _fill(c[3].withValues(alpha: 0.28)),
    );

    final backHill = Path()
      ..moveTo(0, h * 0.74)
      ..cubicTo(w * 0.25, h * 0.62, w * 0.54, h * 0.82, w, h * 0.68)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(backHill, _fill(c[4].withValues(alpha: 0.82)));

    final frontHill = Path()
      ..moveTo(0, h * 0.84)
      ..cubicTo(w * 0.3, h * 0.76, w * 0.56, h * 0.96, w, h * 0.80)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(frontHill, _fill(c[3].withValues(alpha: 0.94)));

    canvas.drawLine(
      Offset(w * 0.08, h * 0.9),
      Offset(w * 0.38, h * 0.9),
      _stroke(c[0].withValues(alpha: 0.28), w * 0.012),
    );
  }

  void _paintGroove(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final c = theme.palette.colors;
    _background(canvas, size, c[0], c[1], angle: 0.7);

    canvas.drawCircle(
      Offset(w * 0.55, h * 0.5),
      w * 0.44,
      _stroke(c[3].withValues(alpha: 0.2), w * 0.012),
    );

    final center = Offset(w * 0.55, h * 0.5);
    canvas.drawCircle(center, w * 0.35, _fill(c[2]));
    for (var i = 1; i <= 5; i++) {
      final radius = w * 0.35 * (1 - i * 0.145);
      canvas.drawCircle(
        center,
        radius,
        _stroke(c[0].withValues(alpha: 0.24 + i * 0.03), w * 0.011),
      );
    }
    canvas.drawCircle(center, w * 0.085, _fill(c[4]));
    canvas.drawCircle(center, w * 0.026, _fill(c[0]));

    final accent = Path()
      ..moveTo(w * 0.08, h * 0.8)
      ..lineTo(w * 0.26, h * 0.8)
      ..lineTo(w * 0.26, h * 0.7)
      ..lineTo(w * 0.16, h * 0.7)
      ..close();
    canvas.drawPath(accent, _fill(c[3].withValues(alpha: 0.92)));
  }

  void _paintArches(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final c = theme.palette.colors;
    _background(canvas, size, c[0], c[1]);

    canvas.drawCircle(
      Offset(w * 0.82, h * 0.16),
      w * 0.075,
      _fill(c[4].withValues(alpha: 0.9)),
    );

    final colors = <Color>[
      c[2],
      Color.lerp(c[2], c[1], 0.35)!,
      c[3],
      c[4],
      c[0],
    ];
    const widths = <double>[0.86, 0.68, 0.5, 0.32, 0.15];
    const tops = <double>[0.25, 0.37, 0.49, 0.61, 0.72];
    for (var i = 0; i < widths.length; i++) {
      final left = w * (0.5 - widths[i] / 2);
      final right = w * (0.5 + widths[i] / 2);
      final top = h * tops[i];
      final radius = Radius.circular(w * widths[i] / 2);
      final rrect = RRect.fromRectAndCorners(
        Rect.fromLTRB(left, top, right, h + 1),
        topLeft: radius,
        topRight: radius,
      );
      canvas.drawRRect(rrect, _fill(colors[i]));
    }
    canvas.drawLine(
      Offset(w * 0.5, h * 0.68),
      Offset(w * 0.5, h * 0.88),
      _stroke(c[2].withValues(alpha: 0.4), w * 0.012),
    );
  }

  void _paintDunes(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final c = theme.palette.colors;
    _background(canvas, size, c[0], c[1]);

    canvas.drawCircle(Offset(w * 0.27, h * 0.29), w * 0.11, _fill(c[4]));

    void wave(double base, double amplitude, Color color, double phase) {
      final path = Path()
        ..moveTo(0, h * (base + amplitude * math.sin(phase)))
        ..cubicTo(
          w * 0.23,
          h * (base - amplitude + amplitude * math.sin(phase + 0.4)),
          w * 0.37,
          h * (base + amplitude + amplitude * math.cos(phase)),
          w * 0.56,
          h * (base - amplitude * 0.15 + amplitude * math.sin(phase + 1.1)),
        )
        ..cubicTo(
          w * 0.74,
          h * (base - amplitude * 1.1 + amplitude * math.cos(phase)),
          w * 0.88,
          h * (base + amplitude * 0.4),
          w,
          h * (base - amplitude * 0.35),
        )
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close();
      canvas.drawPath(path, _fill(color));
    }

    wave(0.58, 0.035, c[4].withValues(alpha: 0.88), 0.2);
    wave(0.68, 0.04, c[2], 1.1);
    wave(0.79, 0.045, c[3], 2.0);
    wave(0.9, 0.03, Color.lerp(c[3], Colors.black, 0.18)!, 0.8);

    canvas.drawLine(
      Offset(w * 0.08, h * 0.9),
      Offset(w * 0.4, h * 0.9),
      _stroke(c[4].withValues(alpha: 0.5), w * 0.012),
    );
  }

  void _paintGrid(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final c = theme.palette.colors;
    _background(canvas, size, c[0], c[1]);

    final linePaint = _stroke(c[2].withValues(alpha: 0.14), w * 0.009);
    for (var i = 1; i < 6; i++) {
      final x = w * i / 6;
      final y = h * i / 6;
      canvas.drawLine(Offset(x, 0), Offset(x, h), linePaint);
      canvas.drawLine(Offset(0, y), Offset(w, y), linePaint);
    }

    canvas.drawLine(
      Offset(w * 0.02, h * 0.9),
      Offset(w * 0.56, h * 0.2),
      Paint()
        ..color = c[4]
        ..strokeWidth = w * 0.095
        ..strokeCap = StrokeCap.butt,
    );

    final center = Offset(w * 0.63, h * 0.42);
    canvas.drawCircle(center, w * 0.235, _fill(c[3]));
    canvas.drawCircle(center, w * 0.06, _fill(c[0].withValues(alpha: 0.8)));
    canvas.drawCircle(
      center,
      w * 0.3,
      _stroke(c[2].withValues(alpha: 0.55), w * 0.012),
    );
  }

  void _paintBloom(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final c = theme.palette.colors;
    _background(canvas, size, c[0], c[1]);

    canvas.drawCircle(
      Offset(w * 0.5, h * 0.48),
      w * 0.37,
      _stroke(c[3].withValues(alpha: 0.32), w * 0.01),
    );

    final center = Offset(w * 0.5, h * 0.48);
    final petalColors = <Color>[c[2], c[3], c[4], c[2]];
    for (var i = 0; i < 4; i++) {
      final angle = i * math.pi / 2 + 0.55;
      final offset = Offset(math.cos(angle), math.sin(angle)) * w * 0.15;
      canvas.drawCircle(
        center + offset,
        w * 0.235,
        _fill(petalColors[i].withValues(alpha: 0.88)),
      );
    }
    canvas.drawCircle(center, w * 0.075, _fill(c[0].withValues(alpha: 0.9)));
    canvas.drawCircle(center, w * 0.026, _fill(c[3]));
  }

  void _paintSplit(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final c = theme.palette.colors;
    canvas.drawRect(Offset.zero & size, _fill(c[0]));

    final split = Path()
      ..moveTo(w * 0.48, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h)
      ..lineTo(w * 0.18, h)
      ..close();
    canvas.drawPath(split, _fill(c[1]));

    canvas.drawCircle(Offset(w * 0.81, h * 0.19), w * 0.062, _fill(c[2]));

    final bars = <({double y, double width, Color color})>[
      (y: 0.40, width: 0.66, color: c[2]),
      (y: 0.56, width: 0.5, color: c[3]),
      (y: 0.72, width: 0.34, color: c[4]),
    ];
    for (final bar in bars) {
      final left = w * 0.14;
      final height = h * 0.085;
      final rrect = RRect.fromRectAndRadius(
        Rect.fromLTWH(left, h * bar.y, w * bar.width, height),
        Radius.circular(height / 2),
      );
      canvas.drawRRect(rrect, _fill(bar.color));
    }
  }

  void _paintBars(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final c = theme.palette.colors;
    _background(canvas, size, c[0], c[1]);

    const heights = <double>[0.3, 0.56, 0.42, 0.74, 0.5];
    final colors = <Color>[c[2], c[3], c[4], c[2], c[3]];
    final barWidth = w * 0.085;
    final gap = w * 0.055;
    final total = 5 * barWidth + 4 * gap;
    final startX = (w - total) / 2;
    final bottom = h * 0.83;

    for (var i = 0; i < heights.length; i++) {
      final height = h * heights[i];
      final rrect = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          startX + i * (barWidth + gap),
          bottom - height,
          barWidth,
          height,
        ),
        Radius.circular(barWidth / 2),
      );
      canvas.drawRRect(rrect, _fill(colors[i]));
    }

    canvas.drawLine(
      Offset(w * 0.12, h * 0.87),
      Offset(w * 0.88, h * 0.87),
      _stroke(c[2].withValues(alpha: 0.32), w * 0.012),
    );
    canvas.drawCircle(
      Offset(w * 0.82, h * 0.17),
      w * 0.05,
      _fill(c[4].withValues(alpha: 0.9)),
    );
  }

  @override
  bool shouldRepaint(covariant _CoverPainter oldDelegate) {
    return oldDelegate.theme.palette != theme.palette ||
        oldDelegate.theme.style != theme.style;
  }
}
