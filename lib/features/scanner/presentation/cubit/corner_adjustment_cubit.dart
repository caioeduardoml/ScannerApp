import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scanner_app/features/scanner/domain/entities/document_point.dart';
import 'package:scanner_app/features/scanner/domain/entities/document_quad.dart';
import 'package:scanner_app/features/scanner/domain/entities/scanned_page.dart';
import 'corner_adjustment_state.dart';

/// Controla o ajuste fino manual dos 4 vertices apos a captura.
class CornerAdjustmentCubit extends Cubit<CornerAdjustmentState> {
  CornerAdjustmentCubit({required ScannedPage initialPage})
      : super(
          CornerAdjustmentState(
            page: initialPage,
            initialQuad: initialPage.quad,
          ),
        );

  void startDraggingCorner(int cornerIndex) {
    emit(state.copyWith(activeCornerIndex: cornerIndex));
  }

  void updateCorner(int cornerIndex, DocumentPoint normalizedPoint) {
    final updatedQuad = state.currentQuad.updateCorner(
      cornerIndex,
      normalizedPoint,
    );
    emit(
      state.copyWith(
        page: state.page.copyWith(quad: updatedQuad),
        activeCornerIndex: cornerIndex,
      ),
    );
  }

  void endDraggingCorner() {
    emit(state.copyWith(clearActiveCorner: true));
  }

  /// Restaura os vertices originais sugeridos pela deteccao automatica.
  void resetToDetectedQuad() {
    emit(
      state.copyWith(
        page: state.page.copyWith(quad: state.initialQuad),
        clearActiveCorner: true,
      ),
    );
  }

  /// Expande o recorte para toda a foto (util quando o documento ocupa o frame inteiro).
  void selectFullFrame() {
    const fullQuad = DocumentQuad(
      topLeft: DocumentPoint(x: 0.02, y: 0.02),
      topRight: DocumentPoint(x: 0.98, y: 0.02),
      bottomRight: DocumentPoint(x: 0.98, y: 0.98),
      bottomLeft: DocumentPoint(x: 0.02, y: 0.98),
      confidence: 1.0,
    );
    emit(
      state.copyWith(
        page: state.page.copyWith(quad: fullQuad),
        clearActiveCorner: true,
      ),
    );
  }
}
