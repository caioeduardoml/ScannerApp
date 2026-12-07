import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:opencv_dart/opencv_dart.dart' as cv;
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:scanner_app/core/error/exceptions.dart';
import 'package:scanner_app/features/export/domain/entities/export_config.dart';

/// Parametros serializaveis enviados ao Isolate de exportacao.
final class _ExportIsolatePayload {
  const _ExportIsolatePayload({
    required this.sourceImagePaths,
    required this.outputDirectory,
    required this.baseFileName,
    required this.format,
    required this.jpegQuality,
    required this.pdfPagePreset,
  });

  final List<String> sourceImagePaths;
  final String outputDirectory;
  final String baseFileName;
  final ExportFormat format;
  final int jpegQuality;
  final PdfPagePreset pdfPagePreset;
}

/// Servico responsavel por gerar arquivos PDF multipagina e imagens JPG/PNG
/// integralmente fora da UI thread via Isolate.run.
class PdfGeneratorService {
  const PdfGeneratorService();

  /// Executa a geracao em Isolate e retorna a lista de caminhos finais + tamanho total.
  Future<({List<String> filePaths, int totalBytes})> generate({
    required List<String> sourceImagePaths,
    required String outputDirectory,
    required ExportConfig config,
  }) async {
    final payload = _ExportIsolatePayload(
      sourceImagePaths: sourceImagePaths,
      outputDirectory: outputDirectory,
      baseFileName: config.sanitizedFileName,
      format: config.format,
      jpegQuality: config.jpegQuality.clamp(50, 100),
      pdfPagePreset: config.pdfPagePreset,
    );

    try {
      return await Isolate.run(() => _generateExportIsolate(payload));
    } on ExportException {
      rethrow;
    } catch (error) {
      throw ExportException(
        'Falha ao codificar os arquivos de exportacao.',
        error,
      );
    }
  }
}

/// Funcao top-level executada no Isolate secundario.
Future<({List<String> filePaths, int totalBytes})> _generateExportIsolate(
  _ExportIsolatePayload payload,
) async {
  return switch (payload.format) {
    ExportFormat.pdf => _buildPdfDocument(payload),
    ExportFormat.jpeg || ExportFormat.png => _buildOptimizedImages(payload),
  };
}

/// Gera um arquivo PDF unico contendo 1 ou N paginas otimizadas.
Future<({List<String> filePaths, int totalBytes})> _buildPdfDocument(
  _ExportIsolatePayload payload,
) async {
  final document = pw.Document(
    title: payload.baseFileName,
    creator: 'ScannerApp',
    compress: true,
  );

  for (final imagePath in payload.sourceImagePaths) {
    final encoded = _preparePageBytesForPdf(
      imagePath: imagePath,
      jpegQuality: payload.jpegQuality,
    );

    final pageFormat = switch (payload.pdfPagePreset) {
      PdfPagePreset.a4 => PdfPageFormat.a4,
      PdfPagePreset.letter => PdfPageFormat.letter,
      PdfPagePreset.fitImage => PdfPageFormat(
          encoded.width.toDouble(),
          encoded.height.toDouble(),
          marginAll: 0,
        ),
    };

    final pdfImage = pw.MemoryImage(encoded.bytes);

    document.addPage(
      pw.Page(
        pageFormat: pageFormat,
        margin: payload.pdfPagePreset == PdfPagePreset.fitImage
            ? pw.EdgeInsets.zero
            : const pw.EdgeInsets.all(12),
        build: (_) => pw.Center(
          child: pw.Image(pdfImage, fit: pw.BoxFit.contain),
        ),
      ),
    );
  }

  final pdfBytes = await document.save();
  final outputPath = _resolveUniquePath(
    directory: payload.outputDirectory,
    fileName: payload.baseFileName,
    extension: 'pdf',
  );

  final outputFile = File(outputPath);
  await outputFile.writeAsBytes(pdfBytes, flush: true);

  return (
    filePaths: [outputPath],
    totalBytes: pdfBytes.length,
  );
}

/// Re-codifica a pagina em JPEG controlado para evitar PDFs excessivamente pesados.
({Uint8List bytes, int width, int height}) _preparePageBytesForPdf({
  required String imagePath,
  required int jpegQuality,
}) {
  cv.Mat? mat;
  cv.VecI32? params;

  try {
    mat = cv.imread(imagePath, flags: cv.IMREAD_COLOR);
    if (mat.isEmpty) {
      throw ExportException('Nao foi possivel ler a pagina: $imagePath');
    }

    params = cv.VecI32.fromList([cv.IMWRITE_JPEG_QUALITY, jpegQuality]);
    final (ok, encodedBytes) = cv.imencode('.jpg', mat, params: params);
    if (!ok || encodedBytes.isEmpty) {
      throw const ExportException('Falha ao comprimir imagem para o PDF.');
    }

    return (
      bytes: encodedBytes,
      width: mat.cols,
      height: mat.rows,
    );
  } finally {
    params?.dispose();
    mat?.dispose();
  }
}

/// Gera arquivos JPG ou PNG individuais para cada pagina da sessao.
Future<({List<String> filePaths, int totalBytes})> _buildOptimizedImages(
  _ExportIsolatePayload payload,
) async {
  final generatedPaths = <String>[];
  var totalBytes = 0;
  final isMultiPage = payload.sourceImagePaths.length > 1;
  final ext = payload.format.extension;

  for (int i = 0; i < payload.sourceImagePaths.length; i++) {
    final sourcePath = payload.sourceImagePaths[i];
    final suffix =
        isMultiPage ? '_p${(i + 1).toString().padLeft(2, '0')}' : '';
    final outputPath = _resolveUniquePath(
      directory: payload.outputDirectory,
      fileName: '${payload.baseFileName}$suffix',
      extension: ext,
    );

    cv.Mat? mat;
    cv.VecI32? params;

    try {
      mat = cv.imread(sourcePath, flags: cv.IMREAD_COLOR);
      if (mat.isEmpty) {
        throw ExportException('Nao foi possivel ler a imagem: $sourcePath');
      }

      params = payload.format == ExportFormat.jpeg
          ? cv.VecI32.fromList([cv.IMWRITE_JPEG_QUALITY, payload.jpegQuality])
          : cv.VecI32.fromList([cv.IMWRITE_PNG_COMPRESSION, 6]);

      final saved = cv.imwrite(outputPath, mat, params: params);
      if (!saved) {
        throw ExportException('Falha ao gravar imagem exportada: $outputPath');
      }

      final stat = await File(outputPath).stat();
      totalBytes += stat.size;
      generatedPaths.add(outputPath);
    } finally {
      params?.dispose();
      mat?.dispose();
    }
  }

  return (
    filePaths: generatedPaths,
    totalBytes: totalBytes,
  );
}

/// Evita sobrescrever exportacoes anteriores caso o usuario reutilize o mesmo nome.
String _resolveUniquePath({
  required String directory,
  required String fileName,
  required String extension,
}) {
  var candidate = p.join(directory, '$fileName.$extension');
  if (!File(candidate).existsSync()) {
    return candidate;
  }

  final timestamp = DateTime.now().millisecondsSinceEpoch;
  candidate = p.join(directory, '${fileName}_$timestamp.$extension');
  return candidate;
}
