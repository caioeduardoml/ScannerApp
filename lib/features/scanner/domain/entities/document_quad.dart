import 'package:equatable/equatable.dart';
import 'document_point.dart';

/// Representa os 4 vertices ordenados do documento no sentido horario:
/// topLeft -> topRight -> bottomRight -> bottomLeft.
final class DocumentQuad extends Equatable {
  const DocumentQuad({
    required this.topLeft,
    required this.topRight,
    required this.bottomRight,
    required this.bottomLeft,
    this.confidence = 1.0,
  });

  final DocumentPoint topLeft;
  final DocumentPoint topRight;
  final DocumentPoint bottomRight;
  final DocumentPoint bottomLeft;

  /// Grau de confianca da deteccao automatica [0.0, 1.0].
  /// Quando ajustado manualmente pelo usuario, assume 1.0.
  final double confidence;

  /// Enquadramento padrao de fallback com margem nas bordas.
  static const DocumentQuad defaultFallback = DocumentQuad(
    topLeft: DocumentPoint(x: 0.1, y: 0.12),
    topRight: DocumentPoint(x: 0.9, y: 0.12),
    bottomRight: DocumentPoint(x: 0.9, y: 0.88),
    bottomLeft: DocumentPoint(x: 0.1, y: 0.88),
    confidence: 0.0,
  );

  /// Ordena 4 pontos arbitrarios na sequencia horaria canonica para homografia.
  factory DocumentQuad.fromUnorderedPoints(
    List<DocumentPoint> points, {
    double confidence = 1.0,
  }) {
    if (points.length != 4) {
      return defaultFallback;
    }

    final bySum = List<DocumentPoint>.from(points)
      ..sort((a, b) => (a.x + a.y).compareTo(b.x + b.y));
    final byDiff = List<DocumentPoint>.from(points)
      ..sort((a, b) => (a.y - a.x).compareTo(b.y - b.x));

    return DocumentQuad(
      topLeft: bySum.first.clamp(),
      bottomRight: bySum.last.clamp(),
      topRight: byDiff.first.clamp(),
      bottomLeft: byDiff.last.clamp(),
      confidence: confidence.clamp(0.0, 1.0),
    );
  }

  List<DocumentPoint> get corners => [
        topLeft,
        topRight,
        bottomRight,
        bottomLeft,
      ];

  /// Calcula a area normalizada via formula de Shoelace para descartar contornos degenerados.
  double get normalizedArea {
    final pts = corners;
    double sum = 0.0;
    for (int i = 0; i < 4; i++) {
      final next = (i + 1) % 4;
      sum += (pts[i].x * pts[next].y) - (pts[next].x * pts[i].y);
    }
    return sum.abs() * 0.5;
  }

  /// Verifica se os 4 vertices formam um quadrilatero estritamente convexo
  /// (sem arestas cruzadas ou colineares), evitando distorcoes na homografia.
  bool get isConvex {
    final pts = corners;
    double? expectedSign;
    const epsilon = 1e-6;

    for (int i = 0; i < 4; i++) {
      final a = pts[i];
      final b = pts[(i + 1) % 4];
      final c = pts[(i + 2) % 4];

      final cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x);
      if (cross.abs() <= epsilon) {
        return false;
      }

      if (expectedSign == null) {
        expectedSign = cross;
      } else if ((cross > 0) != (expectedSign > 0)) {
        return false;
      }
    }
    return true;
  }

  /// Verifica se o quadrilatero e convexo e possui area minima razoavel (>= 8% do frame).
  bool get isValidForCrop => isConvex && normalizedArea >= 0.08;

  /// Suaviza a transicao entre o poligono anterior e o recem-detectado (evita tremulacao).
  DocumentQuad smoothTowards(DocumentQuad target, {double alpha = 0.35}) {
    return DocumentQuad(
      topLeft: topLeft.lerp(target.topLeft, alpha),
      topRight: topRight.lerp(target.topRight, alpha),
      bottomRight: bottomRight.lerp(target.bottomRight, alpha),
      bottomLeft: bottomLeft.lerp(target.bottomLeft, alpha),
      confidence: target.confidence,
    );
  }

  /// Expande levemente os 4 vertices a partir do centro para criar uma margem
  /// de seguranca e evitar cortar textos ou linhas proximas as bordas da folha.
  DocumentQuad expandByMargin(double ratio) {
    if (ratio <= 0) return this;
    final cx = (topLeft.x + topRight.x + bottomRight.x + bottomLeft.x) / 4.0;
    final cy = (topLeft.y + topRight.y + bottomRight.y + bottomLeft.y) / 4.0;

    DocumentPoint expand(DocumentPoint pt) {
      return DocumentPoint(
        x: cx + (pt.x - cx) * (1.0 + ratio),
        y: cy + (pt.y - cy) * (1.0 + ratio),
      ).clamp();
    }

    return DocumentQuad(
      topLeft: expand(topLeft),
      topRight: expand(topRight),
      bottomRight: expand(bottomRight),
      bottomLeft: expand(bottomLeft),
      confidence: confidence,
    );
  }

  /// Atualiza um vertice especifico pelo indice [0..3].
  DocumentQuad updateCorner(int index, DocumentPoint newPoint) {
    final clamped = newPoint.clamp();
    return switch (index) {
      0 => copyWith(topLeft: clamped, confidence: 1.0),
      1 => copyWith(topRight: clamped, confidence: 1.0),
      2 => copyWith(bottomRight: clamped, confidence: 1.0),
      3 => copyWith(bottomLeft: clamped, confidence: 1.0),
      _ => this,
    };
  }

  DocumentQuad copyWith({
    DocumentPoint? topLeft,
    DocumentPoint? topRight,
    DocumentPoint? bottomRight,
    DocumentPoint? bottomLeft,
    double? confidence,
  }) {
    return DocumentQuad(
      topLeft: (topLeft ?? this.topLeft).clamp(),
      topRight: (topRight ?? this.topRight).clamp(),
      bottomRight: (bottomRight ?? this.bottomRight).clamp(),
      bottomLeft: (bottomLeft ?? this.bottomLeft).clamp(),
      confidence: confidence ?? this.confidence,
    );
  }

  @override
  List<Object?> get props => [
        topLeft,
        topRight,
        bottomRight,
        bottomLeft,
        confidence,
      ];
}
