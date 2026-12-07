import 'package:scanner_app/features/document_processing/domain/entities/image_filter_mode.dart';
import 'package:scanner_app/features/document_processing/domain/repositories/document_processing_repository.dart';
import 'package:scanner_app/features/scanner/domain/entities/scanned_page.dart';

/// Caso de uso que aplica o pipeline de otimizacao OpenCV a uma pagina capturada.
class ProcessDocumentPageUseCase {
  const ProcessDocumentPageUseCase(this._repository);

  final DocumentProcessingRepository _repository;

  Future<ScannedPage> call({
    required ScannedPage page,
    ImageFilterMode? filterMode,
    int? rotationDegrees,
  }) {
    return _repository.processPage(
      page: page,
      filterMode: filterMode,
      rotationDegrees: rotationDegrees,
    );
  }
}
