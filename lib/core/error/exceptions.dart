/// Excecoes tipadas lancadas pela camada de dados e servicos nativos.
sealed class AppException implements Exception {
  const AppException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() => '$runtimeType: $message';
}

final class CameraFailureException extends AppException {
  const CameraFailureException(super.message, [super.cause]);
}

final class PermissionDeniedException extends AppException {
  const PermissionDeniedException(
    super.message, {
    this.isPermanentlyDenied = false,
  });

  final bool isPermanentlyDenied;
}

final class EdgeDetectionException extends AppException {
  const EdgeDetectionException(super.message, [super.cause]);
}

final class ImageProcessingException extends AppException {
  const ImageProcessingException(super.message, [super.cause]);
}

final class ExportException extends AppException {
  const ExportException(super.message, [super.cause]);
}
