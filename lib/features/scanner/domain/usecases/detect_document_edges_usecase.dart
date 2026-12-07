import 'dart:typed_data';
import 'package:scanner_app/features/scanner/domain/entities/document_quad.dart';
import 'package:scanner_app/features/scanner/domain/repositories/scanner_repository.dart';

/// Caso de uso para detectar bordas em foto capturada ou frame em tempo real.
class DetectDocumentEdgesUseCase {
  const DetectDocumentEdgesUseCase(this._repository);

  final ScannerRepository _repository;

  Future<DocumentQuad> fromFile(String imagePath) {
    return _repository.detectEdgesFromFile(imagePath);
  }

  Future<DocumentQuad?> fromLumaFrame({
    required Uint8List lumaBytes,
    required int width,
    required int height,
    required int bytesPerRow,
    required int sensorOrientation,
  }) {
    return _repository.detectEdgesFromLumaFrame(
      lumaBytes: lumaBytes,
      width: width,
      height: height,
      bytesPerRow: bytesPerRow,
      sensorOrientation: sensorOrientation,
    );
  }

  Future<void> dispose() => _repository.dispose();
}
