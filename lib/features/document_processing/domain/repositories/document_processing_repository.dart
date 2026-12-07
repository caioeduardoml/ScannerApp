import 'package:scanner_app/features/document_processing/domain/entities/image_filter_mode.dart';
import 'package:scanner_app/features/scanner/domain/entities/scanned_page.dart';

/// Contrato do repositorio responsavel pelo processamento de imagem (Etapa 2).
abstract interface class DocumentProcessingRepository {
  /// Executa correcao de perspectiva, remocao de sombras e realce de texto fora da UI thread.
  Future<ScannedPage> processPage({
    required ScannedPage page,
    ImageFilterMode? filterMode,
    int? rotationDegrees,
  });
}
