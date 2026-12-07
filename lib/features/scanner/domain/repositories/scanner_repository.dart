import 'dart:typed_data';
import 'package:scanner_app/features/scanner/domain/entities/document_quad.dart';

/// Contrato do repositorio responsavel pela deteccao de bordas de documentos.
abstract interface class ScannerRepository {
  /// Detecta os 4 vertices do documento a partir de um arquivo de imagem capturado.
  Future<DocumentQuad> detectEdgesFromFile(String imagePath);

  /// Detecta os 4 vertices em tempo real a partir do plano Y (luminancia) de um frame YUV420.
  Future<DocumentQuad?> detectEdgesFromLumaFrame({
    required Uint8List lumaBytes,
    required int width,
    required int height,
    required int bytesPerRow,
    required int sensorOrientation,
  });

  /// Libera recursos nativos do detector (ex.: ML Kit ObjectDetector).
  Future<void> dispose();
}
