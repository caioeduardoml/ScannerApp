import 'package:equatable/equatable.dart';
import 'package:scanner_app/features/document_processing/domain/entities/image_filter_mode.dart';
import 'package:scanner_app/features/scanner/domain/entities/scanned_page.dart';

/// Estados da tela de otimizacao visual (Etapa 2).
final class ProcessingState extends Equatable {
  const ProcessingState({
    required this.page,
    this.isProcessing = false,
    this.errorMessage,
  });

  final ScannedPage page;
  final bool isProcessing;
  final String? errorMessage;

  ImageFilterMode get selectedFilter => page.filterMode;
  bool get canConfirm => !isProcessing && page.processedImagePath != null;

  ProcessingState copyWith({
    ScannedPage? page,
    bool? isProcessing,
    String? errorMessage,
    bool clearError = false,
  }) {
    return ProcessingState(
      page: page ?? this.page,
      isProcessing: isProcessing ?? this.isProcessing,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  List<Object?> get props => [page, isProcessing, errorMessage];
}
