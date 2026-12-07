import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:scanner_app/core/di/injection_container.dart';
import 'package:scanner_app/core/storage/temp_file_manager.dart';
import 'package:scanner_app/core/theme/app_theme.dart';
import 'package:scanner_app/features/document_processing/domain/entities/image_filter_mode.dart';
import 'package:scanner_app/features/document_processing/presentation/cubit/processing_cubit.dart';
import 'package:scanner_app/features/document_processing/presentation/pages/document_enhancement_page.dart';
import 'package:scanner_app/features/export/presentation/cubit/session_cubit.dart';
import 'package:scanner_app/features/export/presentation/pages/document_review_page.dart';
import 'package:scanner_app/features/scanner/data/services/neural_document_scanner_service.dart';
import 'package:scanner_app/features/scanner/domain/entities/scanned_page.dart';
import 'package:scanner_app/features/scanner/presentation/cubit/camera_cubit.dart';
import 'package:scanner_app/features/scanner/presentation/pages/camera_capture_page.dart';
import 'package:scanner_app/features/scanner/presentation/pages/corner_adjustment_page.dart';

/// Widget raiz do aplicativo responsavel por prover o SessionCubit
/// e orquestrar a navegacao ponta a ponta entre as 3 etapas do pipeline.
class ScannerApp extends StatelessWidget {
  const ScannerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider<SessionCubit>(
      create: (_) => sl<SessionCubit>(),
      child: MaterialApp(
        title: 'ScannerApp',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark,
        home: const _ScannerFlowHome(),
      ),
    );
  }
}

class _ScannerFlowHome extends StatelessWidget {
  const _ScannerFlowHome();

  /// Abre o fluxo completo de captura: Camera <-> Ajuste de Vertices <-> Otimizacao OpenCV.
  Future<void> _startCaptureFlow(BuildContext context) async {
    final sessionCubit = context.read<SessionCubit>();
    final navigator = Navigator.of(context);
    final tempFileManager = sl<TempFileManager>();

    while (navigator.mounted) {
      var currentPage = await navigator.push<ScannedPage>(
        MaterialPageRoute(
          builder: (_) => BlocProvider<CameraCubit>(
            create: (_) => sl<CameraCubit>(),
            child: CameraCapturePage(
              onPageConfirmed: (page) => navigator.pop(page),
            ),
          ),
        ),
      );

      if (currentPage == null || !navigator.mounted) return;

      var retakeRequested = false;

      while (navigator.mounted) {
        final pageForEnhancement = sessionCubit.state.proEnhanceEnabled
            ? currentPage!.copyWith(filterMode: ImageFilterMode.proEnhance)
            : currentPage!;

        final processedPage = await _openEnhancementScreen(
          navigator,
          pageForEnhancement,
          cancelButtonLabel: 'Voltar ao Recorte',
        );

        if (processedPage != null) {
          sessionCubit.addPage(processedPage);
          return;
        }

        if (!navigator.mounted) return;

        // Usuario optou por "Voltar ao Recorte": reabre ajuste de vertices com a foto atual.
        final reCroppedPage = await navigator.push<ScannedPage>(
          MaterialPageRoute(
            builder: (_) => CornerAdjustmentPage(
              page: currentPage!,
              onConfirm: (page) => navigator.pop(page),
            ),
          ),
        );

        if (reCroppedPage == null) {
          // Usuario clicou em "Refazer Foto": remove captura temporaria e reabre a camera.
          await tempFileManager.deleteFileIfExists(currentPage.originalImagePath);
          retakeRequested = true;
          break;
        }

        currentPage = reCroppedPage;
      }

      if (!retakeRequested) return;
    }
  }

  /// Reabre a tela de otimizacao para trocar filtro ou rotacao de uma pagina ja adicionada.
  Future<void> _editExistingPage(
    BuildContext context,
    ScannedPage existingPage,
  ) async {
    final sessionCubit = context.read<SessionCubit>();
    final navigator = Navigator.of(context);
    final updatedPage = await _openEnhancementScreen(
      navigator,
      existingPage,
      cancelButtonLabel: 'Cancelar',
    );

    if (updatedPage != null) {
      sessionCubit.replacePage(updatedPage);
    }
  }

  Future<ScannedPage?> _openEnhancementScreen(
    NavigatorState navigator,
    ScannedPage page, {
    required String cancelButtonLabel,
  }) {
    return navigator.push<ScannedPage>(
      MaterialPageRoute(
        builder: (_) => BlocProvider<ProcessingCubit>(
          create: (_) => sl<ProcessingCubit>(param1: page),
          child: DocumentEnhancementPage(
            cancelButtonLabel: cancelButtonLabel,
            onPageApproved: (approved) => navigator.pop(approved),
          ),
        ),
      ),
    );
  }

  /// Abre o Google ML Kit Document Scanner (deteccao semantica, auto-rotacao,
  /// dewarping e limpeza neural). Em caso de indisponibilidade, faz fallback para a camera manual.
  Future<void> _startNeuralScanFlow(BuildContext context) async {
    final sessionCubit = context.read<SessionCubit>();
    if (sessionCubit.state.isBusy) return;

    try {
      final scannedImages =
          await sl<NeuralDocumentScannerService>().scanDocuments();
      if (scannedImages.isEmpty) return;

      await sessionCubit.importNeuralScannedImages(scannedImages);
    } catch (_) {
      if (!context.mounted) return;
      await _startCaptureFlow(context);
    }
  }

  /// Abre o seletor multi-imagem da galeria e aplica deteccao + otimizacao em todas.
  Future<void> _importFromGallery(BuildContext context) async {
    final sessionCubit = context.read<SessionCubit>();
    if (sessionCubit.state.isBusy) return;

    final picker = ImagePicker();
    final pickedFiles = await picker.pickMultiImage();
    if (pickedFiles.isEmpty) return;

    final paths = pickedFiles
        .map((file) => file.path)
        .where((path) => path.isNotEmpty)
        .toList(growable: false);

    await sessionCubit.importImages(paths);
  }

  @override
  Widget build(BuildContext context) {
    return DocumentReviewPage(
      onNeuralScan: () => _startNeuralScanFlow(context),
      onAddAnotherPage: () => _startCaptureFlow(context),
      onImportFromGallery: () => _importFromGallery(context),
      onEditPageFilter: (page) => _editExistingPage(context, page),
    );
  }
}
