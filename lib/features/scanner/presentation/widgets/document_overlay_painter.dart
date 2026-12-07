import 'package:flutter/material.dart';
import 'package:scanner_app/features/scanner/domain/entities/document_quad.dart';

/// Desenha o poligono detectado/editavel do documento e a mascara escura externa.
class DocumentOverlayPainter extends CustomPainter {
  const DocumentOverlayPainter({
    required this.imageBounds,
    this.quad,
    this.strokeColor = const Color(0xFF00E5A0),
    this.dimOutside = true,
    this.showGuideFrame = false,
  });

  final Rect imageBounds;
  final DocumentQuad? quad;
  final Color strokeColor;
  final bool dimOutside;
  final bool showGuideFrame;

  @override
  void paint(Canvas canvas, Size size) {
    final currentQuad = quad;
    if (currentQuad == null) {
      if (showGuideFrame) {
        _paintAlignmentGuide(canvas, imageBounds);
      }
      return;
    }

    final points = currentQuad.corners.map((corner) {
      return Offset(
        imageBounds.left + corner.x * imageBounds.width,
        imageBounds.top + corner.y * imageBounds.height,
      );
    }).toList(growable: false);

    final quadPath = Path()
      ..moveTo(points[0].dx, points[0].dy)
      ..lineTo(points[1].dx, points[1].dy)
      ..lineTo(points[2].dx, points[2].dy)
      ..lineTo(points[3].dx, points[3].dy)
      ..close();

    if (dimOutside) {
      final maskPath = Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addPath(quadPath, Offset.zero);

      final maskPaint = Paint()
        ..color = Colors.black.withValues(alpha: 0.48)
        ..style = PaintingStyle.fill;

      canvas.drawPath(maskPath, maskPaint);
    }

    final fillPaint = Paint()
      ..color = strokeColor.withValues(alpha: 0.12)
      ..style = PaintingStyle.fill;
    canvas.drawPath(quadPath, fillPaint);

    final borderPaint = Paint()
      ..color = strokeColor
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(quadPath, borderPaint);
  }

  /// Guia discreto com cantoneiras exibido enquanto nenhum documento e detectado.
  void _paintAlignmentGuide(Canvas canvas, Rect bounds) {
    final guideRect = Rect.fromLTRB(
      bounds.left + bounds.width * 0.1,
      bounds.top + bounds.height * 0.14,
      bounds.right - bounds.width * 0.1,
      bounds.bottom - bounds.height * 0.14,
    );

    const cornerLen = 28.0;
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.7)
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    // Superior esquerdo
    canvas.drawLine(
      guideRect.topLeft,
      guideRect.topLeft + const Offset(cornerLen, 0),
      paint,
    );
    canvas.drawLine(
      guideRect.topLeft,
      guideRect.topLeft + const Offset(0, cornerLen),
      paint,
    );

    // Superior direito
    canvas.drawLine(
      guideRect.topRight,
      guideRect.topRight + const Offset(-cornerLen, 0),
      paint,
    );
    canvas.drawLine(
      guideRect.topRight,
      guideRect.topRight + const Offset(0, cornerLen),
      paint,
    );

    // Inferior direito
    canvas.drawLine(
      guideRect.bottomRight,
      guideRect.bottomRight + const Offset(-cornerLen, 0),
      paint,
    );
    canvas.drawLine(
      guideRect.bottomRight,
      guideRect.bottomRight + const Offset(0, -cornerLen),
      paint,
    );

    // Inferior esquerdo
    canvas.drawLine(
      guideRect.bottomLeft,
      guideRect.bottomLeft + const Offset(cornerLen, 0),
      paint,
    );
    canvas.drawLine(
      guideRect.bottomLeft,
      guideRect.bottomLeft + const Offset(0, -cornerLen),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant DocumentOverlayPainter oldDelegate) {
    return oldDelegate.quad != quad ||
        oldDelegate.imageBounds != imageBounds ||
        oldDelegate.strokeColor != strokeColor ||
        oldDelegate.dimOutside != dimOutside ||
        oldDelegate.showGuideFrame != showGuideFrame;
  }
}
