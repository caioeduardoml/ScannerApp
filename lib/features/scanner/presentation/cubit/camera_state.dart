import 'dart:ui' show Offset;
import 'package:camera/camera.dart';
import 'package:equatable/equatable.dart';
import 'package:scanner_app/features/scanner/domain/entities/document_quad.dart';
import 'package:scanner_app/features/scanner/domain/entities/scanned_page.dart';

/// Estados da tela de captura em tempo real.
sealed class CameraState extends Equatable {
  const CameraState();

  @override
  List<Object?> get props => [];
}

final class CameraInitial extends CameraState {
  const CameraInitial();
}

final class CameraInitializing extends CameraState {
  const CameraInitializing();
}

final class CameraPermissionDenied extends CameraState {
  const CameraPermissionDenied({required this.isPermanentlyDenied});

  final bool isPermanentlyDenied;

  @override
  List<Object?> get props => [isPermanentlyDenied];
}

final class CameraReady extends CameraState {
  const CameraReady({
    required this.controller,
    required this.flashMode,
    this.detectedQuad,
    this.focusPoint,
    this.isCapturing = false,
  });

  final CameraController controller;
  final FlashMode flashMode;
  final DocumentQuad? detectedQuad;
  final Offset? focusPoint;
  final bool isCapturing;

  CameraReady copyWith({
    CameraController? controller,
    FlashMode? flashMode,
    DocumentQuad? detectedQuad,
    bool clearDetectedQuad = false,
    Offset? focusPoint,
    bool clearFocusPoint = false,
    bool? isCapturing,
  }) {
    return CameraReady(
      controller: controller ?? this.controller,
      flashMode: flashMode ?? this.flashMode,
      detectedQuad:
          clearDetectedQuad ? null : (detectedQuad ?? this.detectedQuad),
      focusPoint: clearFocusPoint ? null : (focusPoint ?? this.focusPoint),
      isCapturing: isCapturing ?? this.isCapturing,
    );
  }

  @override
  List<Object?> get props => [
        controller,
        flashMode,
        detectedQuad,
        focusPoint,
        isCapturing,
      ];
}

/// Estado transitorio emitido apos captura e deteccao inicial para navegacao ao ajuste manual.
final class CameraCaptureSuccess extends CameraState {
  const CameraCaptureSuccess({
    required this.page,
    required this.previousReadyState,
  });

  final ScannedPage page;
  final CameraReady previousReadyState;

  @override
  List<Object?> get props => [page, previousReadyState];
}

final class CameraError extends CameraState {
  const CameraError(this.message);

  final String message;

  @override
  List<Object?> get props => [message];
}
