import 'dart:io';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scanner_app/core/storage/temp_file_manager.dart';
import 'package:scanner_app/features/document_processing/domain/entities/image_filter_mode.dart';
import 'package:scanner_app/features/document_processing/domain/usecases/process_document_page_usecase.dart';
import 'package:scanner_app/features/export/domain/entities/export_config.dart';
import 'package:scanner_app/features/export/domain/usecases/export_document_usecase.dart';
import 'package:scanner_app/features/export/domain/usecases/share_document_usecase.dart';
import 'package:scanner_app/features/scanner/domain/entities/document_point.dart';
import 'package:scanner_app/features/scanner/domain/entities/document_quad.dart';
import 'package:scanner_app/features/scanner/domain/entities/scanned_page.dart';
import 'package:scanner_app/features/scanner/domain/usecases/detect_document_edges_usecase.dart';
import 'package:uuid/uuid.dart';
import 'session_state.dart';

/// Gerencia a sessao de paginas escaneadas, importacao em lote da galeria,
/// renomeacao, exportacao em PDF/Imagem e compartilhamento nativo.
class SessionCubit extends Cubit<SessionState> {
  SessionCubit({
    required ExportDocumentUseCase exportDocumentUseCase,
    required ShareDocumentUseCase shareDocumentUseCase,
    required DetectDocumentEdgesUseCase detectEdgesUseCase,
    required ProcessDocumentPageUseCase processPageUseCase,
    required TempFileManager tempFileManager,
    Uuid? uuid,
  })  : _exportDocumentUseCase = exportDocumentUseCase,
        _shareDocumentUseCase = shareDocumentUseCase,
        _detectEdgesUseCase = detectEdgesUseCase,
        _processPageUseCase = processPageUseCase,
        _tempFileManager = tempFileManager,
        _uuid = uuid ?? const Uuid(),
        super(SessionState(documentName: _defaultDocumentName()));

  final ExportDocumentUseCase _exportDocumentUseCase;
  final ShareDocumentUseCase _shareDocumentUseCase;
  final DetectDocumentEdgesUseCase _detectEdgesUseCase;
  final ProcessDocumentPageUseCase _processPageUseCase;
  final TempFileManager _tempFileManager;
  final Uuid _uuid;

  static String _defaultDocumentName() {
    final now = DateTime.now();
    final y = now.year.toString().padLeft(4, '0');
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    return 'Scan_$y$m${d}_$hh$mm';
  }

  void addPage(ScannedPage page) {
    final updated = List<ScannedPage>.from(state.pages)..add(page);
    emit(
      state.copyWith(
        pages: updated,
        selectedIndex: updated.length - 1,
        clearExportResult: true,
        clearError: true,
        clearStatus: true,
      ),
    );
  }

  void replacePage(ScannedPage updatedPage) {
    final index = state.pages.indexWhere((p) => p.id == updatedPage.id);
    if (index < 0) return;

    final updated = List<ScannedPage>.from(state.pages);
    updated[index] = updatedPage;

    emit(
      state.copyWith(
        pages: updated,
        selectedIndex: index,
        clearExportResult: true,
        clearError: true,
        clearStatus: true,
      ),
    );
  }

  void selectPage(int index) {
    if (index < 0 || index >= state.pages.length) return;
    emit(state.copyWith(selectedIndex: index, clearError: true));
  }

  void updateDocumentName(String newName) {
    emit(
      state.copyWith(
        documentName: newName.trim().isEmpty ? state.documentName : newName.trim(),
        clearExportResult: true,
      ),
    );
  }

  void setProEnhanceEnabled(bool enabled) {
    emit(state.copyWith(proEnhanceEnabled: enabled));
  }

  /// Aplica um modo de filtro (ex.: Melhoramento Pro) em todas as paginas da sessao.
  Future<void> applyFilterToAllPages(ImageFilterMode filterMode) async {
    if (state.pages.isEmpty || state.isBusy) return;

    final total = state.pages.length;
    final updatedPages = List<ScannedPage>.from(state.pages);
    var failedCount = 0;

    emit(
      state.copyWith(
        isImporting: true,
        importCurrent: 0,
        importTotal: total,
        clearError: true,
        clearStatus: true,
      ),
    );

    for (int i = 0; i < total; i++) {
      if (isClosed) return;

      emit(state.copyWith(importCurrent: i + 1, importTotal: total));

      final page = updatedPages[i];
      if (page.filterMode == filterMode && page.processedImagePath != null) {
        continue;
      }

      try {
        final previousProcessed = page.processedImagePath;
        final enhanced = await _processPageUseCase(
          page: page,
          filterMode: filterMode,
          rotationDegrees: page.rotationDegrees,
        );
        updatedPages[i] = enhanced;

        if (previousProcessed != null &&
            previousProcessed != enhanced.processedImagePath) {
          await _tempFileManager.deleteFileIfExists(previousProcessed);
        }
      } catch (_) {
        failedCount++;
      }
    }

    if (isClosed) return;

    final feedback = failedCount == 0
        ? '${filterMode.label} aplicado em todas as $total paginas.'
        : '${filterMode.label} aplicado ($failedCount falha(s)).';

    emit(
      state.copyWith(
        pages: updatedPages,
        isImporting: false,
        importCurrent: 0,
        importTotal: 0,
        clearExportResult: true,
        statusMessage: feedback,
        clearError: true,
      ),
    );
  }

  /// Remove uma pagina da sessao e apaga seus arquivos temporarios do cache.
  Future<void> removePage(int index) async {
    if (index < 0 || index >= state.pages.length) return;

    final removed = state.pages[index];
    final updated = List<ScannedPage>.from(state.pages)..removeAt(index);
    final nextIndex =
        updated.isEmpty ? 0 : index.clamp(0, updated.length - 1);

    emit(
      state.copyWith(
        pages: updated,
        selectedIndex: nextIndex,
        clearExportResult: true,
        clearError: true,
        clearStatus: true,
      ),
    );

    await _tempFileManager.deleteFileIfExists(removed.processedImagePath);
    await _tempFileManager.deleteFileIfExists(removed.originalImagePath);
  }

  static const DocumentQuad _fullFrameQuad = DocumentQuad(
    topLeft: DocumentPoint(x: 0.0, y: 0.0),
    topRight: DocumentPoint(x: 1.0, y: 0.0),
    bottomRight: DocumentPoint(x: 1.0, y: 1.0),
    bottomLeft: DocumentPoint(x: 0.0, y: 1.0),
    confidence: 1.0,
  );

  /// Alterna o filtro Magico Pro na pagina atualmente selecionada.
  /// Se ja estiver em Magico Pro, restaura a imagem original escaneada.
  Future<void> toggleMagicProOnSelectedPage() async {
    final page = state.selectedPage;
    if (page == null || state.isBusy) return;

    final targetIndex = state.selectedIndex.clamp(0, state.pages.length - 1);

    if (page.filterMode == ImageFilterMode.proEnhance) {
      final previousProcessed = page.processedImagePath;
      final restored = page.copyWith(
        processedImagePath: page.originalImagePath,
        filterMode: ImageFilterMode.originalCorrected,
        status: PageProcessingStatus.ready,
        clearError: true,
      );

      final updated = List<ScannedPage>.from(state.pages);
      updated[targetIndex] = restored;

      emit(
        state.copyWith(
          pages: updated,
          clearExportResult: true,
          statusMessage: 'Magico Pro desativado nesta pagina.',
          clearError: true,
        ),
      );

      if (previousProcessed != null &&
          previousProcessed != page.originalImagePath) {
        await _tempFileManager.deleteFileIfExists(previousProcessed);
      }
      return;
    }

    emit(
      state.copyWith(
        isImporting: true,
        importCurrent: 1,
        importTotal: 1,
        clearError: true,
        clearStatus: true,
      ),
    );

    try {
      final previousProcessed = page.processedImagePath;
      final enhanced = await _processPageUseCase(
        page: page,
        filterMode: ImageFilterMode.proEnhance,
        rotationDegrees: page.rotationDegrees,
      );

      if (isClosed) return;

      final updated = List<ScannedPage>.from(state.pages);
      updated[targetIndex] = enhanced;

      emit(
        state.copyWith(
          pages: updated,
          isImporting: false,
          importCurrent: 0,
          importTotal: 0,
          clearExportResult: true,
          statusMessage: 'Magico Pro aplicado nesta pagina.',
          clearError: true,
        ),
      );

      if (previousProcessed != null &&
          previousProcessed != page.originalImagePath &&
          previousProcessed != enhanced.processedImagePath) {
        await _tempFileManager.deleteFileIfExists(previousProcessed);
      }
    } catch (error) {
      if (isClosed) return;
      emit(
        state.copyWith(
          isImporting: false,
          importCurrent: 0,
          importTotal: 0,
          errorMessage: 'Nao foi possivel aplicar o Magico Pro: $error',
        ),
      );
    }
  }

  /// Importa imagens ja corrigidas pelo Google ML Kit Document Scanner
  /// sem aplicar o Magico Pro automaticamente ao clicar em Avancar.
  /// O usuario decide na tela de revisao se deseja aplicar o Magico Pro.
  Future<void> importNeuralScannedImages(
    List<String> sourceImagePaths, {
    bool applyProRefinement = false,
  }) async {
    if (sourceImagePaths.isEmpty || state.isBusy) return;

    final refineWithPro = applyProRefinement;
    final total = sourceImagePaths.length;
    final importedPages = <ScannedPage>[];
    var failedCount = 0;

    emit(
      state.copyWith(
        isImporting: true,
        importCurrent: 0,
        importTotal: total,
        clearError: true,
        clearStatus: true,
      ),
    );

    for (int i = 0; i < total; i++) {
      if (isClosed) return;

      emit(state.copyWith(importCurrent: i + 1, importTotal: total));

      String? copiedPath;
      try {
        final sourceFile = File(sourceImagePaths[i]);
        if (!await sourceFile.exists()) {
          failedCount++;
          continue;
        }

        copiedPath = await _tempFileManager.createTempImagePath(
          prefix: 'mlkit_scan',
        );
        await sourceFile.copy(copiedPath);

        final basePage = ScannedPage(
          id: _uuid.v4(),
          originalImagePath: copiedPath,
          processedImagePath: copiedPath,
          quad: _fullFrameQuad,
          filterMode: refineWithPro
              ? ImageFilterMode.proEnhance
              : ImageFilterMode.originalCorrected,
          status: PageProcessingStatus.ready,
          createdAt: DateTime.now(),
        );

        if (refineWithPro) {
          final refined = await _processPageUseCase(
            page: basePage,
            filterMode: ImageFilterMode.proEnhance,
            rotationDegrees: 0,
          );
          importedPages.add(refined);
        } else {
          importedPages.add(basePage);
        }
      } catch (_) {
        failedCount++;
        await _tempFileManager.deleteFileIfExists(copiedPath);
      }
    }

    if (isClosed) return;

    if (importedPages.isEmpty) {
      emit(
        state.copyWith(
          isImporting: false,
          importCurrent: 0,
          importTotal: 0,
          errorMessage: 'Nao foi possivel importar as paginas escaneadas.',
        ),
      );
      return;
    }

    final previousCount = state.pages.length;
    final updatedPages = List<ScannedPage>.from(state.pages)
      ..addAll(importedPages);

    final count = importedPages.length;
    final baseMessage = count == 1
        ? '1 pagina escaneada com IA Neural.'
        : '$count paginas escaneadas com IA Neural.';
    final feedback = failedCount > 0
        ? '$baseMessage ($failedCount falha(s).)'
        : baseMessage;

    emit(
      state.copyWith(
        pages: updatedPages,
        selectedIndex: previousCount,
        isImporting: false,
        importCurrent: 0,
        importTotal: 0,
        clearExportResult: true,
        statusMessage: feedback,
        clearError: true,
      ),
    );
  }

  /// Importa uma ou mais imagens da galeria, detecta bordas e aplica o pipeline
  /// de melhoramento OpenCV em todas sequencialmente (em Isolate) para evitar OOM.
  Future<void> importImages(
    List<String> sourceImagePaths, {
    ImageFilterMode? filterMode,
  }) async {
    if (sourceImagePaths.isEmpty || state.isBusy) return;

    final effectiveFilter = filterMode ??
        (state.proEnhanceEnabled
            ? ImageFilterMode.proEnhance
            : ImageFilterMode.cleanColor);
    final total = sourceImagePaths.length;
    final importedPages = <ScannedPage>[];
    var failedCount = 0;

    emit(
      state.copyWith(
        isImporting: true,
        importCurrent: 0,
        importTotal: total,
        clearError: true,
        clearStatus: true,
      ),
    );

    for (int i = 0; i < total; i++) {
      if (isClosed) return;

      emit(
        state.copyWith(
          importCurrent: i + 1,
          importTotal: total,
        ),
      );

      String? copiedPath;
      try {
        final sourceFile = File(sourceImagePaths[i]);
        if (!await sourceFile.exists()) {
          failedCount++;
          continue;
        }

        copiedPath = await _tempFileManager.createTempImagePath(
          prefix: 'gallery_import',
        );
        await sourceFile.copy(copiedPath);

        DocumentQuad detectedQuad;
        try {
          detectedQuad = await _detectEdgesUseCase.fromFile(copiedPath);
        } catch (_) {
          detectedQuad = DocumentQuad.defaultFallback;
        }

        final rawPage = ScannedPage(
          id: _uuid.v4(),
          originalImagePath: copiedPath,
          quad: detectedQuad,
          filterMode: effectiveFilter,
          createdAt: DateTime.now(),
        );

        final enhancedPage = await _processPageUseCase(
          page: rawPage,
          filterMode: effectiveFilter,
          rotationDegrees: 0,
        );

        importedPages.add(enhancedPage);
      } catch (_) {
        failedCount++;
        await _tempFileManager.deleteFileIfExists(copiedPath);
      }
    }

    if (isClosed) return;

    if (importedPages.isEmpty) {
      emit(
        state.copyWith(
          isImporting: false,
          importCurrent: 0,
          importTotal: 0,
          errorMessage: 'Nao foi possivel importar e otimizar as imagens selecionadas.',
        ),
      );
      return;
    }

    final previousCount = state.pages.length;
    final updatedPages = List<ScannedPage>.from(state.pages)
      ..addAll(importedPages);

    final importedCount = importedPages.length;
    final baseMessage = importedCount == 1
        ? '1 imagem importada e otimizada.'
        : '$importedCount imagens importadas e otimizadas.';
    final feedback = failedCount > 0
        ? '$baseMessage ($failedCount nao puderam ser processadas.)'
        : baseMessage;

    emit(
      state.copyWith(
        pages: updatedPages,
        selectedIndex: previousCount,
        isImporting: false,
        importCurrent: 0,
        importTotal: 0,
        clearExportResult: true,
        statusMessage: feedback,
        clearError: true,
      ),
    );
  }

  /// Exporta o documento atual conforme configuracao e opcionalmente abre o compartilhamento.
  Future<ExportResult?> exportDocument(
    ExportConfig config, {
    bool shareAfterExport = false,
  }) async {
    if (state.pages.isEmpty || state.isBusy) return null;

    emit(
      state.copyWith(
        documentName: config.documentName,
        isExporting: true,
        clearError: true,
        clearStatus: true,
      ),
    );

    try {
      final result = await _exportDocumentUseCase(
        pages: state.pages,
        config: config,
      );

      final sizeKb = (result.totalSizeBytes / 1024).toStringAsFixed(1);
      final feedback = config.saveToGallery && config.format != ExportFormat.pdf
          ? '${config.format.label} salvo na galeria ($sizeKb KB).'
          : '${config.format.label} salvo com sucesso ($sizeKb KB).';

      emit(
        state.copyWith(
          isExporting: false,
          lastExportResult: result,
          statusMessage: feedback,
          clearError: true,
        ),
      );

      if (shareAfterExport) {
        await _shareDocumentUseCase(result, subject: config.documentName);
      }

      return result;
    } catch (error) {
      emit(
        state.copyWith(
          isExporting: false,
          errorMessage: 'Erro ao exportar documento: $error',
        ),
      );
      return null;
    }
  }

  /// Compartilha o ultimo arquivo gerado ou exporta rapidamente em PDF A4 antes de compartilhar.
  Future<void> shareQuickPdf() async {
    final existing = state.lastExportResult;
    if (existing != null) {
      try {
        await _shareDocumentUseCase(existing, subject: state.documentName);
      } catch (error) {
        emit(state.copyWith(errorMessage: 'Erro ao compartilhar: $error'));
      }
      return;
    }

    await exportDocument(
      ExportConfig(
        documentName: state.documentName,
        format: ExportFormat.pdf,
      ),
      shareAfterExport: true,
    );
  }

  /// Encerra a sessao atual e limpa todos os temporarios do cache.
  Future<void> clearSession() async {
    emit(SessionState(documentName: _defaultDocumentName()));
    await _tempFileManager.clearSessionCache();
  }
}
