import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scanner_app/features/scanner/domain/entities/document_point.dart';
import 'package:scanner_app/features/scanner/domain/entities/document_quad.dart';
import 'package:scanner_app/features/scanner/domain/entities/scanned_page.dart';
import 'package:scanner_app/features/scanner/presentation/cubit/corner_adjustment_cubit.dart';
import 'package:scanner_app/features/scanner/presentation/cubit/corner_adjustment_state.dart';

void main() {
  final initialPage = ScannedPage(
    id: 'page-1',
    originalImagePath: '/tmp/raw_1.jpg',
    quad: DocumentQuad.defaultFallback,
    createdAt: DateTime(2026, 1, 1),
  );

  group('CornerAdjustmentCubit', () {
    blocTest<CornerAdjustmentCubit, CornerAdjustmentState>(
      'atualiza vertice arrastado e restaura quad original ao chamar resetToDetectedQuad',
      build: () => CornerAdjustmentCubit(initialPage: initialPage),
      act: (cubit) {
        cubit.startDraggingCorner(0);
        cubit.updateCorner(0, const DocumentPoint(x: 0.2, y: 0.2));
        cubit.endDraggingCorner();
        cubit.resetToDetectedQuad();
      },
      expect: () => [
        isA<CornerAdjustmentState>()
            .having((s) => s.activeCornerIndex, 'activeCornerIndex', 0),
        isA<CornerAdjustmentState>()
            .having(
              (s) => s.currentQuad.topLeft,
              'topLeft',
              const DocumentPoint(x: 0.2, y: 0.2),
            )
            .having((s) => s.canConfirm, 'canConfirm', isTrue),
        isA<CornerAdjustmentState>()
            .having((s) => s.activeCornerIndex, 'activeCornerIndex', isNull),
        isA<CornerAdjustmentState>().having(
          (s) => s.currentQuad,
          'currentQuad',
          DocumentQuad.defaultFallback,
        ),
      ],
    );

    blocTest<CornerAdjustmentCubit, CornerAdjustmentState>(
      'desabilita canConfirm quando o usuario cria um poligono concavo',
      build: () => CornerAdjustmentCubit(initialPage: initialPage),
      act: (cubit) {
        cubit.updateCorner(2, const DocumentPoint(x: 0.2, y: 0.2));
      },
      expect: () => [
        isA<CornerAdjustmentState>()
            .having((s) => s.currentQuad.isConvex, 'isConvex', isFalse)
            .having((s) => s.canConfirm, 'canConfirm', isFalse),
      ],
    );

    blocTest<CornerAdjustmentCubit, CornerAdjustmentState>(
      'selectFullFrame expande o recorte para toda a foto',
      build: () => CornerAdjustmentCubit(initialPage: initialPage),
      act: (cubit) => cubit.selectFullFrame(),
      expect: () => [
        isA<CornerAdjustmentState>()
            .having(
              (s) => s.currentQuad.topLeft,
              'topLeft',
              const DocumentPoint(x: 0.02, y: 0.02),
            )
            .having(
              (s) => s.currentQuad.bottomRight,
              'bottomRight',
              const DocumentPoint(x: 0.98, y: 0.98),
            )
            .having((s) => s.canConfirm, 'canConfirm', isTrue),
      ],
    );
  });
}
