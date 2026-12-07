import 'dart:io';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scanner_app/core/storage/temp_file_manager.dart';
import 'package:scanner_app/features/document_processing/domain/entities/image_filter_mode.dart';
import 'package:scanner_app/features/document_processing/domain/usecases/process_document_page_usecase.dart';
import 'package:scanner_app/features/scanner/domain/entities/scanned_page.dart';
import 'processing_state.dart';

/// Gerencia o processamento OpenCV da pagina atual, troca rapida de filtros,
/// rotacao e cache local de variantes para alternancia instantanea.
class ProcessingCubit extends Cubit<ProcessingState> {
  ProcessingCubit({
    required ScannedPage initialPage,
    required ProcessDocumentPageUseCase processPageUseCase,
    required TempFileManager tempFileManager,
  })  : _processPageUseCase = processPageUseCase,
        _tempFileManager = tempFileManager,
        _initialProcessedPath = initialPage.processedImagePath,
        super(ProcessingState(page: initialPage));

  final ProcessDocumentPageUseCase _processPageUseCase;
  final TempFileManager _tempFileManager;
  final String? _initialProcessedPath;

  /// Cache em memoria dos caminhos ja processados por (filtro, rotacao).
  final Map<(ImageFilterMode, int), String> _variantCache = {};

  /// Token incremental para descartar resultados atrasados caso o usuario troque de filtro rapido.
  int _activeRequestToken = 0;

  /// Executa o processamento inicial assim que a tela abre.
  Future<void> processInitial() async {
    await _runProcessing(
      filterMode: state.page.filterMode,
      rotationDegrees: state.page.rotationDegrees,
    );
  }

  /// Altera o modo de filtro (ex.: Documento Nitido P&B, Colorido Limpo, Original).
  Future<void> selectFilter(ImageFilterMode filterMode) async {
    if (filterMode == state.selectedFilter &&
        state.page.processedImagePath != null &&
        !state.isProcessing) {
      return;
    }

    await _runProcessing(
      filterMode: filterMode,
      rotationDegrees: state.page.rotationDegrees,
    );
  }

  /// Rotaciona o documento em +90 graus no sentido horario.
  Future<void> rotateClockwise() async {
    final nextRotation = (state.page.rotationDegrees + 90) % 360;
    await _runProcessing(
      filterMode: state.selectedFilter,
      rotationDegrees: nextRotation,
    );
  }

  Future<void> _runProcessing({
    required ImageFilterMode filterMode,
    required int rotationDegrees,
  }) async {
    final cacheKey = (filterMode, rotationDegrees);
    final cachedPath = _variantCache[cacheKey];

    // Se ja existe variante processada no cache da sessao, aplica instantaneamente.
    if (cachedPath != null && await File(cachedPath).exists()) {
      emit(
        state.copyWith(
          page: state.page.copyWith(
            processedImagePath: cachedPath,
            filterMode: filterMode,
            rotationDegrees: rotationDegrees,
            status: PageProcessingStatus.ready,
            clearError: true,
          ),
          isProcessing: false,
          clearError: true,
        ),
      );
      return;
    }

    final token = ++_activeRequestToken;

    emit(
      state.copyWith(
        page: state.page.copyWith(
          filterMode: filterMode,
          rotationDegrees: rotationDegrees,
          status: PageProcessingStatus.processing,
        ),
        isProcessing: true,
        clearError: true,
      ),
    );

    try {
      final processedPage = await _processPageUseCase(
        page: state.page,
        filterMode: filterMode,
        rotationDegrees: rotationDegrees,
      );

      if (isClosed || token != _activeRequestToken) return;

      final processedPath = processedPage.processedImagePath;
      if (processedPath != null) {
        _variantCache[cacheKey] = processedPath;
      }

      emit(
        state.copyWith(
          page: processedPage,
          isProcessing: false,
          clearError: true,
        ),
      );
    } catch (error) {
      if (isClosed || token != _activeRequestToken) return;

      emit(
        state.copyWith(
          page: state.page.copyWith(
            status: PageProcessingStatus.failed,
            errorMessage: error.toString(),
          ),
          isProcessing: false,
          errorMessage: 'Nao foi possivel otimizar o documento. Tente novamente.',
        ),
      );
    }
  }

  /// Remove variantes temporarias nao escolhidas ao confirmar a pagina final.
  Future<void> cleanupUnusedVariants() async {
    final keptPath = state.page.processedImagePath;
    for (final path in _variantCache.values) {
      if (path != keptPath) {
        await _tempFileManager.deleteFileIfExists(path);
      }
    }
    if (_initialProcessedPath != null && _initialProcessedPath != keptPath) {
      await _tempFileManager.deleteFileIfExists(_initialProcessedPath);
    }
    _variantCache.removeWhere((_, path) => path != keptPath);
  }

  /// Remove todas as variantes geradas nesta tela quando o usuario cancela/volta,
  /// preservando a imagem processada anterior caso esteja editando uma pagina existente.
  Future<void> cleanupOnCancel() async {
    for (final path in _variantCache.values) {
      if (path != _initialProcessedPath) {
        await _tempFileManager.deleteFileIfExists(path);
      }
    }
    _variantCache.clear();
  }
}
