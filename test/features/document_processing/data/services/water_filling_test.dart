import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:scanner_app/features/document_processing/data/services/opencv_processor_service.dart';

void main() {
  group('computeWaterFillingSurface', () {
    test('mantem H >= G em todos os pixels e preenche vales de texto escuro', () {
      const width = 40;
      const height = 40;
      final pixels = Uint8List(width * height);

      // Papel uniforme em luminancia 220 com um traco escuro de texto no centro (20).
      for (int y = 0; y < height; y++) {
        for (int x = 0; x < width; x++) {
          final isStroke = y == 20 && x >= 10 && x <= 30;
          pixels[y * width + x] = isStroke ? 20 : 220;
        }
      }

      final surface = computeWaterFillingSurface(
        pixels,
        width: width,
        height: height,
      );

      for (int i = 0; i < pixels.length; i++) {
        expect(surface[i], greaterThanOrEqualTo(pixels[i]));
      }

      // O vale do texto (pixel 20) deve ser preenchido ate proximo do nivel do papel (220).
      final strokeCenter = surface[20 * width + 20];
      expect(strokeCenter, greaterThan(190));
    });

    test('acompanha gradiente global de sombra sem estourar area sombreada', () {
      const width = 48;
      const height = 48;
      final pixels = Uint8List(width * height);

      // Gradiente horizontal de sombra: esquerda clara (230) -> direita sombreada (110).
      for (int y = 0; y < height; y++) {
        for (int x = 0; x < width; x++) {
          final t = x / (width - 1);
          pixels[y * width + x] = (230 - t * 120).round();
        }
      }

      final surface = computeWaterFillingSurface(
        pixels,
        width: width,
        height: height,
      );

      final litSide = surface[24 * width + 4];
      final shadowSide = surface[24 * width + 43];

      // A superficie de iluminacao deve permanecer maior no lado iluminado do que no sombreado.
      expect(litSide, greaterThan(shadowSide + 30));
    });
  });
}
