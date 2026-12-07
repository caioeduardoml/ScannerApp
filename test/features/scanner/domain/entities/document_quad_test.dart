import 'package:flutter_test/flutter_test.dart';
import 'package:scanner_app/features/scanner/domain/entities/document_point.dart';
import 'package:scanner_app/features/scanner/domain/entities/document_quad.dart';

void main() {
  group('DocumentQuad', () {
    test('ordena 4 pontos arbitrarios no sentido horario canonico', () {
      const unordered = [
        DocumentPoint(x: 0.9, y: 0.8),
        DocumentPoint(x: 0.1, y: 0.2),
        DocumentPoint(x: 0.1, y: 0.8),
        DocumentPoint(x: 0.9, y: 0.2),
      ];

      final quad = DocumentQuad.fromUnorderedPoints(unordered, confidence: 0.9);

      expect(quad.topLeft, const DocumentPoint(x: 0.1, y: 0.2));
      expect(quad.topRight, const DocumentPoint(x: 0.9, y: 0.2));
      expect(quad.bottomRight, const DocumentPoint(x: 0.9, y: 0.8));
      expect(quad.bottomLeft, const DocumentPoint(x: 0.1, y: 0.8));
      expect(quad.confidence, 0.9);
    });

    test('calcula normalizedArea corretamente para um retangulo', () {
      const quad = DocumentQuad(
        topLeft: DocumentPoint(x: 0.1, y: 0.2),
        topRight: DocumentPoint(x: 0.9, y: 0.2),
        bottomRight: DocumentPoint(x: 0.9, y: 0.7),
        bottomLeft: DocumentPoint(x: 0.1, y: 0.7),
      );

      // Largura 0.8 * altura 0.5 = 0.4
      expect(quad.normalizedArea, closeTo(0.4, 1e-6));
      expect(quad.isConvex, isTrue);
      expect(quad.isValidForCrop, isTrue);
    });

    test('rejeita quadrilatero com area menor que 8% do frame', () {
      const tinyQuad = DocumentQuad(
        topLeft: DocumentPoint(x: 0.4, y: 0.4),
        topRight: DocumentPoint(x: 0.6, y: 0.4),
        bottomRight: DocumentPoint(x: 0.6, y: 0.6),
        bottomLeft: DocumentPoint(x: 0.4, y: 0.6),
      );

      // Area = 0.2 * 0.2 = 0.04 (< 0.08)
      expect(tinyQuad.isConvex, isTrue);
      expect(tinyQuad.isValidForCrop, isFalse);
    });

    test('rejeita quadrilatero concavo (vertice puxado para dentro)', () {
      const concaveQuad = DocumentQuad(
        topLeft: DocumentPoint(x: 0.1, y: 0.1),
        topRight: DocumentPoint(x: 0.9, y: 0.1),
        bottomRight: DocumentPoint(x: 0.3, y: 0.3),
        bottomLeft: DocumentPoint(x: 0.1, y: 0.9),
      );

      expect(concaveQuad.isConvex, isFalse);
      expect(concaveQuad.isValidForCrop, isFalse);
    });

    test('rejeita quadrilatero auto-intersectante (arestas cruzadas)', () {
      const crossedQuad = DocumentQuad(
        topLeft: DocumentPoint(x: 0.1, y: 0.1),
        topRight: DocumentPoint(x: 0.9, y: 0.9),
        bottomRight: DocumentPoint(x: 0.9, y: 0.1),
        bottomLeft: DocumentPoint(x: 0.1, y: 0.9),
      );

      expect(crossedQuad.isConvex, isFalse);
      expect(crossedQuad.isValidForCrop, isFalse);
    });

    test('rejeita pontos colineares', () {
      const collinearQuad = DocumentQuad(
        topLeft: DocumentPoint(x: 0.1, y: 0.1),
        topRight: DocumentPoint(x: 0.5, y: 0.1),
        bottomRight: DocumentPoint(x: 0.9, y: 0.1),
        bottomLeft: DocumentPoint(x: 0.1, y: 0.9),
      );

      expect(collinearQuad.isConvex, isFalse);
      expect(collinearQuad.isValidForCrop, isFalse);
    });

    test('updateCorner aplica clamp [0.0, 1.0] e define confianca 1.0', () {
      final updated = DocumentQuad.defaultFallback.updateCorner(
        0,
        const DocumentPoint(x: -0.5, y: 1.4),
      );

      expect(updated.topLeft, const DocumentPoint(x: 0.0, y: 1.0));
      expect(updated.confidence, 1.0);
    });
  });
}
