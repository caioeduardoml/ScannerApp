import 'package:scanner_app/features/export/domain/entities/export_config.dart';
import 'package:scanner_app/features/export/domain/repositories/export_repository.dart';

/// Caso de uso para acionar o compartilhamento nativo dos arquivos exportados.
class ShareDocumentUseCase {
  const ShareDocumentUseCase(this._repository);

  final ExportRepository _repository;

  Future<void> call(ExportResult result, {String? subject}) {
    return _repository.shareExportedFiles(result, subject: subject);
  }
}
