import 'dart:math' as math;
import 'package:equatable/equatable.dart';

/// Representa um ponto normalizado [0.0, 1.0] em relacao a largura e altura da imagem.
/// O uso de coordenadas normalizadas evita desalinhamentos entre o preview da camera
/// e a imagem capturada em alta resolucao.
final class DocumentPoint extends Equatable {
  const DocumentPoint({
    required this.x,
    required this.y,
  });

  final double x;
  final double y;

  /// Garante que o ponto permaneca dentro dos limites validos da imagem [0.0, 1.0].
  DocumentPoint clamp() {
    return DocumentPoint(
      x: x.clamp(0.0, 1.0),
      y: y.clamp(0.0, 1.0),
    );
  }

  /// Converte o ponto normalizado para coordenadas absolutas em pixels.
  ({double px, double py}) toPixels({
    required double imageWidth,
    required double imageHeight,
  }) {
    return (px: x * imageWidth, py: y * imageHeight);
  }

  /// Cria um ponto normalizado a partir de coordenadas em pixels.
  factory DocumentPoint.fromPixels({
    required double px,
    required double py,
    required double imageWidth,
    required double imageHeight,
  }) {
    if (imageWidth <= 0 || imageHeight <= 0) {
      return const DocumentPoint(x: 0.0, y: 0.0);
    }
    return DocumentPoint(
      x: (px / imageWidth).clamp(0.0, 1.0),
      y: (py / imageHeight).clamp(0.0, 1.0),
    );
  }

  /// Interpolacao linear usada para suavizacao temporal (EMA) do overlay da camera.
  DocumentPoint lerp(DocumentPoint target, double alpha) {
    final t = alpha.clamp(0.0, 1.0);
    return DocumentPoint(
      x: x + (target.x - x) * t,
      y: y + (target.y - y) * t,
    );
  }

  /// Calcula a distancia euclidiana entre dois pontos no espaco normalizado.
  double distanceTo(DocumentPoint other) {
    final dx = x - other.x;
    final dy = y - other.y;
    return math.sqrt(dx * dx + dy * dy);
  }

  @override
  List<Object?> get props => [x, y];
}
