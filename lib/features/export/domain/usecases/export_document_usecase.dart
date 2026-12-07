import 'package:scanner_app/core/error/exceptions.dart';
import 'package:scanner_app/features/export/domain/entities/export_config.dart';
import 'package:scanner_app/features/export/domain/repositories/export_repository.dart';
import 'package:scanner_app/features/scanner/domain/entities/scanned_page.dart';

/// Caso de uso para exportar a sessao atual em PDF ou imagens (JPG/PNG).
class ExportDocumentUseCase {
  const ExportDocumentUseCase(this._repository);

  final ExportRepository _repository;

  Future<ExportResult> call({
    required List<ScannedPage> pages,
    required ExportConfig config,
  }) {
    if (pages.isEmpty) {
      throw const ExportException(
        'Adicione pelo menos uma pagina antes de exportar.',
      );
    }
    return _repository.exportDocument(pages: pages, config: config);
  }
}
