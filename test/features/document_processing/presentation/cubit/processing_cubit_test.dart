import 'dart:io';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scanner_app/core/storage/temp_file_manager.dart';
import 'package:scanner_app/features/document_processing/domain/entities/image_filter_mode.dart';
import 'package:scanner_app/features/document_processing/domain/usecases/process_document_page_usecase.dart';
import 'package:scanner_app/features/document_processing/presentation/cubit/processing_cubit.dart';
import 'package:scanner_app/features/document_processing/presentation/cubit/processing_state.dart';
import 'package:scanner_app/features/scanner/domain/entities/document_quad.dart';
import 'package:scanner_app/features/scanner/domain/entities/scanned_page.dart';

class _MockProcessDocumentPageUseCase extends Mock
    implements ProcessDocumentPageUseCase {}

class _MockTempFileManager extends Mock implements TempFileManager {}

void main() {
  late _MockProcessDocumentPageUseCase processPageUseCase;
  late _MockTempFileManager tempFileManager;
  late Directory tempDir;

  final basePage = ScannedPage(
    id: 'page-1',
    originalImagePath: '/tmp/original.jpg',
    quad: DocumentQuad.defaultFallback,
    createdAt: DateTime(2026, 1, 1),
  );

  setUpAll(() {
    registerFallbackValue(basePage);
    registerFallbackValue(ImageFilterMode.cleanColor);
  });

  setUp(() async {
    processPageUseCase = _MockProcessDocumentPageUseCase();
    tempFileManager = _MockTempFileManager();
    tempDir = await Directory.systemTemp.createTemp('processing_cubit_test_');

    when(() => tempFileManager.deleteFileIfExists(any()))
        .thenAnswer((_) async {});
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<String> createFakeProcessedFile(String name) async {
    final file = File('${tempDir.path}/$name');
    await file.writeAsBytes(const [1, 2, 3]);
    return file.path;
  }

  group('ProcessingCubit', () {
    blocTest<ProcessingCubit, ProcessingState>(
      'processInitial processa a pagina e emite estado pronto',
      setUp: () async {
        final outputPath = await createFakeProcessedFile('clean_0.jpg');
        when(
          () => processPageUseCase(
            page: any(named: 'page'),
            filterMode: ImageFilterMode.cleanColor,
            rotationDegrees: 0,
          ),
        ).thenAnswer(
          (_) async => basePage.copyWith(
            processedImagePath: outputPath,
            filterMode: ImageFilterMode.cleanColor,
            rotationDegrees: 0,
            status: PageProcessingStatus.ready,
          ),
        );
      },
      build: () => ProcessingCubit(
        initialPage: basePage,
        processPageUseCase: processPageUseCase,
        tempFileManager: tempFileManager,
      ),
      act: (cubit) => cubit.processInitial(),
      expect: () => [
        isA<ProcessingState>()
            .having((s) => s.isProcessing, 'isProcessing', isTrue),
        isA<ProcessingState>()
            .having((s) => s.isProcessing, 'isProcessing', isFalse)
            .having((s) => s.canConfirm, 'canConfirm', isTrue)
            .having(
              (s) => s.page.status,
              'status',
              PageProcessingStatus.ready,
            ),
      ],
    );

    test(
      'reutiliza cache ao voltar para filtro ja processado e limpa variantes descartadas',
      () async {
        final cleanPath = await createFakeProcessedFile('clean_0.jpg');
        final bwPath = await createFakeProcessedFile('bw_0.jpg');

        when(
          () => processPageUseCase(
            page: any(named: 'page'),
            filterMode: ImageFilterMode.cleanColor,
            rotationDegrees: 0,
          ),
        ).thenAnswer(
          (_) async => basePage.copyWith(
            processedImagePath: cleanPath,
            filterMode: ImageFilterMode.cleanColor,
            status: PageProcessingStatus.ready,
          ),
        );

        when(
          () => processPageUseCase(
            page: any(named: 'page'),
            filterMode: ImageFilterMode.sharpDocumentBw,
            rotationDegrees: 0,
          ),
        ).thenAnswer(
          (_) async => basePage.copyWith(
            processedImagePath: bwPath,
            filterMode: ImageFilterMode.sharpDocumentBw,
            status: PageProcessingStatus.ready,
          ),
        );

        final cubit = ProcessingCubit(
          initialPage: basePage,
          processPageUseCase: processPageUseCase,
          tempFileManager: tempFileManager,
        );
        addTearDown(cubit.close);

        await cubit.processInitial();
        await cubit.selectFilter(ImageFilterMode.sharpDocumentBw);
        // Volta para cleanColor: deve usar cache sem nova chamada ao usecase.
        await cubit.selectFilter(ImageFilterMode.cleanColor);

        verify(
          () => processPageUseCase(
            page: any(named: 'page'),
            filterMode: ImageFilterMode.cleanColor,
            rotationDegrees: 0,
          ),
        ).called(1);

        await cubit.cleanupUnusedVariants();
        verify(() => tempFileManager.deleteFileIfExists(bwPath)).called(1);
        verifyNever(() => tempFileManager.deleteFileIfExists(cleanPath));
      },
    );

    test(
      'cleanupOnCancel remove novas variantes mas preserva imagem processada inicial',
      () async {
        final existingPath = await createFakeProcessedFile('existing.jpg');
        final newVariantPath = await createFakeProcessedFile('new_bw.jpg');
        final existingPage = basePage.copyWith(processedImagePath: existingPath);

        when(
          () => processPageUseCase(
            page: any(named: 'page'),
            filterMode: ImageFilterMode.sharpDocumentBw,
            rotationDegrees: 0,
          ),
        ).thenAnswer(
          (_) async => existingPage.copyWith(
            processedImagePath: newVariantPath,
            filterMode: ImageFilterMode.sharpDocumentBw,
            status: PageProcessingStatus.ready,
          ),
        );

        final cubit = ProcessingCubit(
          initialPage: existingPage,
          processPageUseCase: processPageUseCase,
          tempFileManager: tempFileManager,
        );
        addTearDown(cubit.close);

        await cubit.selectFilter(ImageFilterMode.sharpDocumentBw);
        await cubit.cleanupOnCancel();

        verify(() => tempFileManager.deleteFileIfExists(newVariantPath))
            .called(1);
        verifyNever(() => tempFileManager.deleteFileIfExists(existingPath));
      },
    );
  });
}
