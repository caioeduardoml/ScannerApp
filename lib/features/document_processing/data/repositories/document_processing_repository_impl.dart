import 'package:scanner_app/core/storage/temp_file_manager.dart';
import 'package:scanner_app/features/document_processing/data/services/opencv_processor_service.dart';
import 'package:scanner_app/features/document_processing/domain/entities/image_filter_mode.dart';
import 'package:scanner_app/features/document_processing/domain/entities/processing_request.dart';
import 'package:scanner_app/features/document_processing/domain/repositories/document_processing_repository.dart';
import 'package:scanner_app/features/scanner/domain/entities/scanned_page.dart';

/// Implementacao do repositorio de processamento de imagem.
/// Gerencia arquivos temporarios de saida e delega o processamento pesado ao Isolate OpenCV.
class DocumentProcessingRepositoryImpl implements DocumentProcessingRepository {
  const DocumentProcessingRepositoryImpl({
    required OpenCvProcessorService processorService,
    required TempFileManager tempFileManager,
  })  : _processorService = processorService,
        _tempFileManager = tempFileManager;

  final OpenCvProcessorService _processorService;
  final TempFileManager _tempFileManager;

  @override
  Future<ScannedPage> processPage({
    required ScannedPage page,
    ImageFilterMode? filterMode,
    int? rotationDegrees,
  }) async {
    final targetFilter = filterMode ?? page.filterMode;
    final targetRotation = ((rotationDegrees ?? page.rotationDegrees) % 360 + 360) % 360;

    final outputPath = await _tempFileManager.createTempImagePath(
      prefix: 'processed_${page.id}_${targetFilter.name}_$targetRotation',
    );

    final isProMode = targetFilter == ImageFilterMode.proEnhance;

    final request = ProcessingRequest(
      sourceImagePath: page.originalImagePath,
      outputImagePath: outputPath,
      quad: page.quad,
      filterMode: targetFilter,
      rotationDegrees: targetRotation,
      maxOutputDimension: isProMode ? 3000 : 2480,
      jpegQuality: isProMode ? 95 : 92,
    );

    final processedPath = await _processorService.processDocument(request);

    return page.copyWith(
      processedImagePath: processedPath,
      filterMode: targetFilter,
      rotationDegrees: targetRotation,
      status: PageProcessingStatus.ready,
      clearError: true,
    );
  }
}
