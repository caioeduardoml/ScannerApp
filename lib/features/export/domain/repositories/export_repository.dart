import 'package:scanner_app/features/export/domain/entities/export_config.dart';
import 'package:scanner_app/features/scanner/domain/entities/scanned_page.dart';

/// Contrato do repositorio responsavel pela exportacao e compartilhamento (Etapa 3).
abstract interface class ExportRepository {
  /// Gera PDF (1 ou N paginas) ou imagens otimizadas (JPG/PNG) fora da UI thread.
  Future<ExportResult> exportDocument({
    required List<ScannedPage> pages,
    required ExportConfig config,
  });

  /// Compartilha os arquivos gerados usando o Intent nativo do Android.
  Future<void> shareExportedFiles(
    ExportResult result, {
    String? subject,
  });
}
