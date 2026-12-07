import 'package:equatable/equatable.dart';

/// Falhas de dominio tratadas pela camada de apresentacao.
sealed class Failure extends Equatable {
  const Failure(this.message);

  final String message;

  @override
  List<Object?> get props => [message];
}

final class CameraFailure extends Failure {
  const CameraFailure(super.message);
}

final class PermissionFailure extends Failure {
  const PermissionFailure(
    super.message, {
    this.isPermanentlyDenied = false,
  });

  final bool isPermanentlyDenied;

  @override
  List<Object?> get props => [message, isPermanentlyDenied];
}

final class EdgeDetectionFailure extends Failure {
  const EdgeDetectionFailure(super.message);
}

final class ImageProcessingFailure extends Failure {
  const ImageProcessingFailure(super.message);
}

final class ExportFailure extends Failure {
  const ExportFailure(super.message);
}
