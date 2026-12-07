import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scanner_app/core/storage/temp_file_manager.dart';
import 'package:scanner_app/features/document_processing/domain/usecases/process_document_page_usecase.dart';
import 'package:scanner_app/features/export/domain/usecases/export_document_usecase.dart';
import 'package:scanner_app/features/export/domain/usecases/share_document_usecase.dart';
import 'package:scanner_app/features/export/presentation/cubit/session_cubit.dart';
import 'package:scanner_app/features/export/presentation/pages/document_review_page.dart';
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
  testWidgets(
    'DocumentReviewPage exibe opcoes de Scanner Neural, Camera Manual e Galeria no estado vazio',
    (tester) async {
      final sessionCubit = SessionCubit(
        exportDocumentUseCase: _MockExportDocumentUseCase(),
        shareDocumentUseCase: _MockShareDocumentUseCase(),
        detectEdgesUseCase: _MockDetectDocumentEdgesUseCase(),
        processPageUseCase: _MockProcessDocumentPageUseCase(),
        tempFileManager: _MockTempFileManager(),
      );
      addTearDown(sessionCubit.close);

      var neuralTriggered = false;
      var manualTriggered = false;
      var importTriggered = false;

      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider<SessionCubit>.value(
            value: sessionCubit,
            child: DocumentReviewPage(
              onNeuralScan: () => neuralTriggered = true,
              onAddAnotherPage: () => manualTriggered = true,
              onImportFromGallery: () => importTriggered = true,
              onEditPageFilter: (_) {},
            ),
          ),
        ),
      );

      expect(find.text('Nenhuma pagina escaneada ainda.'), findsOneWidget);
      expect(find.text('Escanear Documento (IA)'), findsOneWidget);
      expect(find.text('Camera Manual (Bordas)'), findsOneWidget);
      expect(find.text('Importar da Galeria'), findsOneWidget);

      await tester.tap(find.text('Escanear Documento (IA)'));
      await tester.pump();
      expect(neuralTriggered, isTrue);

      await tester.tap(find.text('Camera Manual (Bordas)'));
      await tester.pump();
      expect(manualTriggered, isTrue);

      await tester.tap(find.text('Importar da Galeria'));
      await tester.pump();
      expect(importTriggered, isTrue);
    },
  );
}
