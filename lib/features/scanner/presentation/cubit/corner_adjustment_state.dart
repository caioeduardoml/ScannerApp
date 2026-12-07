import 'package:equatable/equatable.dart';
import 'package:scanner_app/features/scanner/domain/entities/document_quad.dart';
import 'package:scanner_app/features/scanner/domain/entities/scanned_page.dart';

/// Estado da tela de ajuste manual dos 4 vertices do documento.
final class CornerAdjustmentState extends Equatable {
  const CornerAdjustmentState({
    required this.page,
    required this.initialQuad,
    this.activeCornerIndex,
  });

  final ScannedPage page;
  final DocumentQuad initialQuad;

  /// Indice do vertice [0..3] sendo arrastado no momento, ou null quando inativo.
  final int? activeCornerIndex;

  DocumentQuad get currentQuad => page.quad;
  bool get canConfirm => currentQuad.isValidForCrop;

  CornerAdjustmentState copyWith({
    ScannedPage? page,
    int? activeCornerIndex,
    bool clearActiveCorner = false,
  }) {
    return CornerAdjustmentState(
      page: page ?? this.page,
      initialQuad: initialQuad,
      activeCornerIndex: clearActiveCorner
          ? null
          : (activeCornerIndex ?? this.activeCornerIndex),
    );
  }

  @override
  List<Object?> get props => [page, initialQuad, activeCornerIndex];
}
