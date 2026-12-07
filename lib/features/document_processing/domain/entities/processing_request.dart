import 'package:equatable/equatable.dart';
import 'package:scanner_app/features/document_processing/domain/entities/image_filter_mode.dart';
import 'package:scanner_app/features/scanner/domain/entities/document_quad.dart';

/// Parametros imutaveis enviados ao Isolate de processamento OpenCV.
/// Utiliza caminhos em disco para manter o trafego entre Isolates minimo.
final class ProcessingRequest extends Equatable {
  const ProcessingRequest({
    required this.sourceImagePath,
    required this.outputImagePath,
    required this.quad,
    required this.filterMode,
    this.rotationDegrees = 0,
    this.maxOutputDimension = 2480,
    this.jpegQuality = 92,
  });

  final String sourceImagePath;
  final String outputImagePath;
  final DocumentQuad quad;
  final ImageFilterMode filterMode;
  final int rotationDegrees;

  /// Teto seguro de resolucao (lado maior) para evitar OutOfMemory em sensores 48MP/108MP.
  final int maxOutputDimension;

  /// Qualidade JPEG do arquivo processado salvo no cache da sessao.
  final int jpegQuality;

  @override
  List<Object?> get props => [
        sourceImagePath,
        outputImagePath,
        quad,
        filterMode,
        rotationDegrees,
        maxOutputDimension,
        jpegQuality,
      ];
}
