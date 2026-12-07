import 'package:equatable/equatable.dart';
import 'package:scanner_app/features/document_processing/domain/entities/image_filter_mode.dart';
import 'document_quad.dart';

/// Estado do processamento de uma pagina individual dentro da sessao.
enum PageProcessingStatus {
  captured,
  processing,
  ready,
  failed,
}

/// Representa uma pagina escaneada e seus metadados de processamento.
/// Armazena caminhos em disco (em vez de bytes em memoria) para evitar OOM.
final class ScannedPage extends Equatable {
  const ScannedPage({
    required this.id,
    required this.originalImagePath,
    required this.quad,
    required this.createdAt,
    this.processedImagePath,
    this.filterMode = ImageFilterMode.cleanColor,
    this.rotationDegrees = 0,
    this.status = PageProcessingStatus.captured,
    this.errorMessage,
  });

  final String id;
  final String originalImagePath;
  final String? processedImagePath;
  final DocumentQuad quad;
  final ImageFilterMode filterMode;
  final int rotationDegrees;
  final PageProcessingStatus status;
  final String? errorMessage;
  final DateTime createdAt;

  String get displayImagePath => processedImagePath ?? originalImagePath;

  ScannedPage copyWith({
    String? processedImagePath,
    DocumentQuad? quad,
    ImageFilterMode? filterMode,
    int? rotationDegrees,
    PageProcessingStatus? status,
    String? errorMessage,
    bool clearError = false,
  }) {
    return ScannedPage(
      id: id,
      originalImagePath: originalImagePath,
      processedImagePath: processedImagePath ?? this.processedImagePath,
      quad: quad ?? this.quad,
      filterMode: filterMode ?? this.filterMode,
      rotationDegrees: (rotationDegrees ?? this.rotationDegrees) % 360,
      status: status ?? this.status,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      createdAt: createdAt,
    );
  }

  @override
  List<Object?> get props => [
        id,
        originalImagePath,
        processedImagePath,
        quad,
        filterMode,
        rotationDegrees,
        status,
        errorMessage,
        createdAt,
      ];
}
