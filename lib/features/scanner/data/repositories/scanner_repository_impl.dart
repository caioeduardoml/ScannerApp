import 'dart:typed_data';
import 'package:scanner_app/features/scanner/data/datasources/edge_detector_datasource.dart';
import 'package:scanner_app/features/scanner/domain/entities/document_quad.dart';
import 'package:scanner_app/features/scanner/domain/repositories/scanner_repository.dart';

/// Implementacao do repositorio de deteccao de bordas delegando ao DataSource hibrido.
class ScannerRepositoryImpl implements ScannerRepository {
  const ScannerRepositoryImpl(this._edgeDetectorDataSource);

  final EdgeDetectorDataSource _edgeDetectorDataSource;

  @override
  Future<DocumentQuad> detectEdgesFromFile(String imagePath) {
    return _edgeDetectorDataSource.detectFromFile(imagePath);
  }

  @override
  Future<DocumentQuad?> detectEdgesFromLumaFrame({
    required Uint8List lumaBytes,
    required int width,
    required int height,
    required int bytesPerRow,
    required int sensorOrientation,
  }) {
    return _edgeDetectorDataSource.detectFromLumaFrame(
      lumaBytes: lumaBytes,
      width: width,
      height: height,
      bytesPerRow: bytesPerRow,
      sensorOrientation: sensorOrientation,
    );
  }

  @override
  Future<void> dispose() => _edgeDetectorDataSource.dispose();
}
