import 'package:scanner_app/features/export/data/services/device_storage_service.dart';
import 'package:scanner_app/features/export/data/services/pdf_generator_service.dart';
import 'package:scanner_app/features/export/domain/entities/export_config.dart';
import 'package:scanner_app/features/export/domain/repositories/export_repository.dart';
import 'package:scanner_app/features/scanner/domain/entities/scanned_page.dart';

/// Implementacao do repositorio de exportacao orquestrando Isolate de codificacao e storage.
class ExportRepositoryImpl implements ExportRepository {
  const ExportRepositoryImpl({
    required PdfGeneratorService pdfGeneratorService,
    required DeviceStorageService deviceStorageService,
  })  : _pdfGeneratorService = pdfGeneratorService,
        _deviceStorageService = deviceStorageService;

  final PdfGeneratorService _pdfGeneratorService;
  final DeviceStorageService _deviceStorageService;

  @override
  Future<ExportResult> exportDocument({
    required List<ScannedPage> pages,
    required ExportConfig config,
  }) async {
    final exportsDir = await _deviceStorageService.getExportsDirectoryPath();
    final imagePaths =
        pages.map((page) => page.displayImagePath).toList(growable: false);

    final generated = await _pdfGeneratorService.generate(
      sourceImagePaths: imagePaths,
      outputDirectory: exportsDir,
      config: config,
    );

    if (config.saveToGallery && config.format != ExportFormat.pdf) {
      await _deviceStorageService.saveImagesToGallery(generated.filePaths);
    }

    return ExportResult(
      filePaths: generated.filePaths,
      format: config.format,
      totalSizeBytes: generated.totalBytes,
      generatedAt: DateTime.now(),
    );
  }

  @override
  Future<void> shareExportedFiles(
    ExportResult result, {
    String? subject,
  }) {
    return _deviceStorageService.shareFiles(
      result.filePaths,
      mimeType: result.format.mimeType,
      subject: subject,
    );
  }
}
