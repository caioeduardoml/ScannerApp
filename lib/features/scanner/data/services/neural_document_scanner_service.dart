import 'package:flutter/services.dart';
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';
import 'package:scanner_app/core/error/exceptions.dart';

/// Servico responsavel por acionar o Google ML Kit Document Scanner (via Play Services).
/// Executa deteccao semantica da folha inteira, auto-rotacao, correcao de curvatura
/// (dewarping) e limpeza neural de fundo/texto diretamente no dispositivo.
class NeuralDocumentScannerService {
  const NeuralDocumentScannerService();

  /// Abre o fluxo nativo do ML Kit Document Scanner e retorna os caminhos das imagens JPEG geradas.
  /// Retorna lista vazia se o usuario cancelar o escaneamento.
  Future<List<String>> scanDocuments({
    int pageLimit = 50,
    bool allowGalleryImport = true,
  }) async {
    final scanner = DocumentScanner(
      options: DocumentScannerOptions(
        documentFormats: const {DocumentFormat.jpeg},
        mode: ScannerMode.full,
        pageLimit: pageLimit,
        isGalleryImport: allowGalleryImport,
      ),
    );

    try {
      final result = await scanner.scanDocument();
      final images = result.images ?? const <String>[];
      return images.where((path) => path.isNotEmpty).toList(growable: false);
    } on PlatformException catch (error) {
      final message = (error.message ?? '').toLowerCase();
      final code = error.code.toLowerCase();
      // Cancelamento pelo usuario nao deve ser tratado como falha.
      if (message.contains('cancel') ||
          message.contains('operation cancelled') ||
          code.contains('cancel')) {
        return const <String>[];
      }
      throw EdgeDetectionException(
        'Nao foi possivel abrir o Scanner Neural do Google ML Kit.',
        error,
      );
    } catch (error) {
      throw EdgeDetectionException(
        'Falha ao executar o Scanner Neural de documentos.',
        error,
      );
    } finally {
      try {
        await scanner.close();
      } catch (_) {
        // Ignora erro de fechamento caso o canal ja tenha sido encerrado.
      }
    }
  }
}
