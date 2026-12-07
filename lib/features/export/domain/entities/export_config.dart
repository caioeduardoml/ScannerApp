import 'package:equatable/equatable.dart';

/// Formatos suportados na Etapa 3 de exportacao.
enum ExportFormat {
  pdf(extension: 'pdf', mimeType: 'application/pdf', label: 'PDF'),
  jpeg(extension: 'jpg', mimeType: 'image/jpeg', label: 'Imagem JPG'),
  png(extension: 'png', mimeType: 'image/png', label: 'Imagem PNG');

  const ExportFormat({
    required this.extension,
    required this.mimeType,
    required this.label,
  });

  final String extension;
  final String mimeType;
  final String label;
}

/// Tamanho de pagina aplicado quando o formato de exportacao for PDF.
enum PdfPagePreset {
  a4,
  letter,
  fitImage,
}

/// Configuracao definida pelo usuario para gerar e salvar/compartilhar o documento.
final class ExportConfig extends Equatable {
  const ExportConfig({
    required this.documentName,
    required this.format,
    this.jpegQuality = 88,
    this.pdfPagePreset = PdfPagePreset.a4,
    this.saveToGallery = false,
  });

  final String documentName;
  final ExportFormat format;
  final int jpegQuality;
  final PdfPagePreset pdfPagePreset;
  final bool saveToGallery;

  String get sanitizedFileName {
    final cleaned = documentName
        .trim()
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll(RegExp(r'\s+'), '_');
    return cleaned.isEmpty ? 'documento_escaneado' : cleaned;
  }

  @override
  List<Object?> get props => [
        documentName,
        format,
        jpegQuality,
        pdfPagePreset,
        saveToGallery,
      ];
}

/// Resultado retornado apos concluir a exportacao em Isolate.
final class ExportResult extends Equatable {
  const ExportResult({
    required this.filePaths,
    required this.format,
    required this.totalSizeBytes,
    required this.generatedAt,
  });

  final List<String> filePaths;
  final ExportFormat format;
  final int totalSizeBytes;
  final DateTime generatedAt;

  @override
  List<Object?> get props => [
        filePaths,
        format,
        totalSizeBytes,
        generatedAt,
      ];
}
