import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scanner_app/core/storage/temp_file_manager.dart';
import 'package:scanner_app/features/document_processing/domain/entities/image_filter_mode.dart';
import 'package:scanner_app/features/document_processing/domain/usecases/process_document_page_usecase.dart';
import 'package:scanner_app/features/export/domain/entities/export_config.dart';
import 'package:scanner_app/features/export/domain/usecases/export_document_usecase.dart';
import 'package:scanner_app/features/export/domain/usecases/share_document_usecase.dart';
import 'package:scanner_app/features/export/presentation/cubit/session_cubit.dart';
import 'package:scanner_app/features/scanner/domain/entities/document_quad.dart';
import 'package:scanner_app/features/scanner/domain/entities/scanned_page.dart';
import 'package:scanner_app/features/scanner/domain/usecases/detect_document_edges_usecase.dart';

class _MockExportDocumentUseCase extends Mock
    implements ExportDocumentUseCase {}

class _MockShareDocumentUseCase extends Mock implements ShareDocumentUseCase {}

class _MockDetectDocumentEdgesUseCase extends Mock
    implements DetectDocumentEdgesUseCase {}

class _MockProcessDocumentPageUseCase extends Mock
    implements ProcessDocumentPageUseCase {}

class _MockTempFileManager extends Mock implements TempFileManager {}

void main() {
  late _MockExportDocumentUseCase exportDocumentUseCase;
  late _MockShareDocumentUseCase shareDocumentUseCase;
  late _MockDetectDocumentEdgesUseCase detectEdgesUseCase;
  late _MockProcessDocumentPageUseCase processPageUseCase;
  late _MockTempFileManager tempFileManager;

  final page1 = ScannedPage(
    id: 'p1',
    originalImagePath: '/tmp/orig_1.jpg',
    processedImagePath: '/tmp/proc_1.jpg',
    quad: DocumentQuad.defaultFallback,
    createdAt: DateTime(2026, 1, 1),
  );

  final page2 = ScannedPage(
    id: 'p2',
    originalImagePath: '/tmp/orig_2.jpg',
    processedImagePath: '/tmp/proc_2.jpg',
    quad: DocumentQuad.defaultFallback,
    createdAt: DateTime(2026, 1, 2),
  );

  setUpAll(() {
    registerFallbackValue(page1);
    registerFallbackValue(ImageFilterMode.cleanColor);
    registerFallbackValue(
      const ExportConfig(
        documentName: 'doc',
        format: ExportFormat.pdf,
      ),
    );
    registerFallbackValue(
      ExportResult(
        filePaths: const ['/tmp/doc.pdf'],
        format: ExportFormat.pdf,
        totalSizeBytes: 1024,
        generatedAt: DateTime(2026, 1, 1),
      ),
    );
  });

  setUp(() {
    exportDocumentUseCase = _MockExportDocumentUseCase();
    shareDocumentUseCase = _MockShareDocumentUseCase();
    detectEdgesUseCase = _MockDetectDocumentEdgesUseCase();
    processPageUseCase = _MockProcessDocumentPageUseCase();
    tempFileManager = _MockTempFileManager();

    when(() => tempFileManager.deleteFileIfExists(any()))
        .thenAnswer((_) async {});
    when(() => tempFileManager.clearSessionCache()).thenAnswer((_) async {});
    when(
      () => shareDocumentUseCase(
        any(),
        subject: any(named: 'subject'),
      ),
    ).thenAnswer((_) async {});
  });

  SessionCubit createCubit() => SessionCubit(
        exportDocumentUseCase: exportDocumentUseCase,
        shareDocumentUseCase: shareDocumentUseCase,
        detectEdgesUseCase: detectEdgesUseCase,
        processPageUseCase: processPageUseCase,
        tempFileManager: tempFileManager,
      );

  group('SessionCubit', () {
    test('adiciona, seleciona, substitui e remove paginas limpando temporarios',
        () async {
      final cubit = createCubit();
      addTearDown(cubit.close);

      cubit.addPage(page1);
      cubit.addPage(page2);
      expect(cubit.state.pages.length, 2);
      expect(cubit.state.selectedIndex, 1);

      final updatedPage1 = page1.copyWith(rotationDegrees: 90);
      cubit.replacePage(updatedPage1);
      expect(cubit.state.pages.first.rotationDegrees, 90);
      expect(cubit.state.selectedIndex, 0);

      await cubit.removePage(0);
      expect(cubit.state.pages.length, 1);
      expect(cubit.state.pages.first.id, 'p2');
      verify(() => tempFileManager.deleteFileIfExists('/tmp/proc_1.jpg'))
          .called(1);
      verify(() => tempFileManager.deleteFileIfExists('/tmp/orig_1.jpg'))
          .called(1);
    });

    test('importImages importa multiplas imagens e aplica melhoramento em todas',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('session_import_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final src1 = File('${tempDir.path}/src_1.jpg')..writeAsBytesSync([1, 2]);
      final src2 = File('${tempDir.path}/src_2.jpg')..writeAsBytesSync([3, 4]);

      var copyCounter = 0;
      when(
        () => tempFileManager.createTempImagePath(
          prefix: any(named: 'prefix'),
          extension: any(named: 'extension'),
        ),
      ).thenAnswer((_) async {
        copyCounter++;
        return '${tempDir.path}/copied_$copyCounter.jpg';
      });

      when(() => detectEdgesUseCase.fromFile(any()))
          .thenAnswer((_) async => DocumentQuad.defaultFallback);

      when(
        () => processPageUseCase(
          page: any(named: 'page'),
          filterMode: any(named: 'filterMode'),
          rotationDegrees: any(named: 'rotationDegrees'),
        ),
      ).thenAnswer((invocation) async {
        final inputPage = invocation.namedArguments[#page] as ScannedPage;
        return inputPage.copyWith(
          processedImagePath: '${inputPage.originalImagePath}_enhanced.jpg',
          status: PageProcessingStatus.ready,
        );
      });

      final cubit = createCubit();
      addTearDown(cubit.close);

      await cubit.importImages([src1.path, src2.path]);

      expect(cubit.state.pages.length, 2);
      expect(cubit.state.isImporting, isFalse);
      expect(cubit.state.selectedIndex, 0);
      expect(cubit.state.errorMessage, isNull);
      expect(cubit.state.statusMessage, '2 imagens importadas e otimizadas.');
      expect(
        cubit.state.pages.every((p) => p.status == PageProcessingStatus.ready),
        isTrue,
      );
      verify(
        () => processPageUseCase(
          page: any(named: 'page'),
          filterMode: ImageFilterMode.cleanColor,
          rotationDegrees: 0,
        ),
      ).called(2);
    });

    test('exporta documento em PDF e compartilha quando shareAfterExport=true',
        () async {
      final exportResult = ExportResult(
        filePaths: const ['/docs/Contrato.pdf'],
        format: ExportFormat.pdf,
        totalSizeBytes: 2048,
        generatedAt: DateTime(2026, 1, 1),
      );

      when(
        () => exportDocumentUseCase(
          pages: any(named: 'pages'),
          config: any(named: 'config'),
        ),
      ).thenAnswer((_) async => exportResult);

      final cubit = createCubit();
      addTearDown(cubit.close);

      cubit.addPage(page1);

      const config = ExportConfig(
        documentName: 'Contrato',
        format: ExportFormat.pdf,
      );

      final result = await cubit.exportDocument(
        config,
        shareAfterExport: true,
      );

      expect(result, exportResult);
      expect(cubit.state.lastExportResult, exportResult);
      expect(cubit.state.isExporting, isFalse);
      expect(cubit.state.errorMessage, isNull);
      verify(
        () => shareDocumentUseCase(exportResult, subject: 'Contrato'),
      ).called(1);
    });

    test(
      'importNeuralScannedImages nao aplica Magico Pro automaticamente e permite alternar depois',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('mlkit_import_');
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });

        final src1 = File('${tempDir.path}/mlkit_1.jpg')
          ..writeAsBytesSync([9, 8]);

        when(
          () => tempFileManager.createTempImagePath(
            prefix: any(named: 'prefix'),
            extension: any(named: 'extension'),
          ),
        ).thenAnswer((_) async => '${tempDir.path}/copied_mlkit_1.jpg');

        when(
          () => processPageUseCase(
            page: any(named: 'page'),
            filterMode: ImageFilterMode.proEnhance,
            rotationDegrees: 0,
          ),
        ).thenAnswer((invocation) async {
          final inputPage = invocation.namedArguments[#page] as ScannedPage;
          return inputPage.copyWith(
            processedImagePath: '${tempDir.path}/copied_mlkit_1_pro.jpg',
            filterMode: ImageFilterMode.proEnhance,
            status: PageProcessingStatus.ready,
          );
        });

        final cubit = createCubit();
        addTearDown(cubit.close);

        await cubit.importNeuralScannedImages([src1.path]);

        expect(cubit.state.pages.length, 1);
        expect(
          cubit.state.pages.first.filterMode,
          ImageFilterMode.originalCorrected,
        );
        verifyNever(
          () => processPageUseCase(
            page: any(named: 'page'),
            filterMode: any(named: 'filterMode'),
            rotationDegrees: any(named: 'rotationDegrees'),
          ),
        );

        // Usuario escolhe aplicar Magico Pro manualmente ao lado de Ajustar.
        await cubit.toggleMagicProOnSelectedPage();
        expect(
          cubit.state.pages.first.filterMode,
          ImageFilterMode.proEnhance,
        );
        expect(
          cubit.state.statusMessage,
          'Magico Pro aplicado nesta pagina.',
        );

        // Usuario desativa Magico Pro e volta ao original.
        await cubit.toggleMagicProOnSelectedPage();
        expect(
          cubit.state.pages.first.filterMode,
          ImageFilterMode.originalCorrected,
        );
        expect(
          cubit.state.statusMessage,
          'Magico Pro desativado nesta pagina.',
        );
      },
    );

    test('applyFilterToAllPages aplica Magico Pro em todas as paginas',
        () async {
      when(
        () => processPageUseCase(
          page: any(named: 'page'),
          filterMode: ImageFilterMode.proEnhance,
          rotationDegrees: any(named: 'rotationDegrees'),
        ),
      ).thenAnswer((invocation) async {
        final inputPage = invocation.namedArguments[#page] as ScannedPage;
        return inputPage.copyWith(
          processedImagePath: '${inputPage.originalImagePath}_pro.jpg',
          filterMode: ImageFilterMode.proEnhance,
          status: PageProcessingStatus.ready,
        );
      });

      final cubit = createCubit();
      addTearDown(cubit.close);

      cubit.setProEnhanceEnabled(true);
      expect(cubit.state.proEnhanceEnabled, isTrue);

      cubit.addPage(page1);
      cubit.addPage(page2);

      await cubit.applyFilterToAllPages(ImageFilterMode.proEnhance);

      expect(
        cubit.state.pages
            .every((p) => p.filterMode == ImageFilterMode.proEnhance),
        isTrue,
      );
      expect(
        cubit.state.statusMessage,
        'Magico Pro aplicado em todas as 2 paginas.',
      );
      verify(() => tempFileManager.deleteFileIfExists('/tmp/proc_1.jpg'))
          .called(1);
      verify(() => tempFileManager.deleteFileIfExists('/tmp/proc_2.jpg'))
          .called(1);
    });

    test('clearSession limpa paginas e aciona limpeza de cache', () async {
      final cubit = createCubit();
      addTearDown(cubit.close);

      cubit.addPage(page1);
      await cubit.clearSession();

      expect(cubit.state.pages, isEmpty);
      expect(cubit.state.hasPages, isFalse);
      verify(() => tempFileManager.clearSessionCache()).called(1);
    });
  });
}
