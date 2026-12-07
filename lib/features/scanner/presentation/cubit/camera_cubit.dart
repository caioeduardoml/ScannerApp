import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Offset;
import 'package:camera/camera.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:scanner_app/core/storage/temp_file_manager.dart';
import 'package:scanner_app/features/scanner/domain/entities/document_quad.dart';
import 'package:scanner_app/features/scanner/domain/entities/scanned_page.dart';
import 'package:scanner_app/features/scanner/domain/usecases/detect_document_edges_usecase.dart';
import 'package:uuid/uuid.dart';
import 'camera_state.dart';

/// Gerencia o ciclo de vida da camera, foco por toque, flash,
/// deteccao de bordas em tempo real (com throttling) e captura em alta resolucao.
class CameraCubit extends Cubit<CameraState> {
  CameraCubit({
    required DetectDocumentEdgesUseCase detectEdgesUseCase,
    required TempFileManager tempFileManager,
    Uuid? uuid,
  })  : _detectEdgesUseCase = detectEdgesUseCase,
        _tempFileManager = tempFileManager,
        _uuid = uuid ?? const Uuid(),
        super(const CameraInitial());

  final DetectDocumentEdgesUseCase _detectEdgesUseCase;
  final TempFileManager _tempFileManager;
  final Uuid _uuid;

  CameraController? _controller;
  bool _isInitializing = false;
  bool _isStreaming = false;
  bool _isDetectingFrame = false;
  DateTime _lastFrameAnalyzedAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _missedFramesCount = 0;
  Timer? _focusIndicatorTimer;

  static const Duration _frameInterval = Duration(milliseconds: 220);
  static const int _maxMissedFramesBeforeClear = 4;

  /// Solicita permissao e inicializa a camera traseira principal.
  Future<void> initializeCamera() async {
    if (_isInitializing) return;
    _isInitializing = true;

    emit(const CameraInitializing());

    try {
      final permissionStatus = await Permission.camera.request();
      if (!permissionStatus.isGranted) {
        if (!isClosed) {
          emit(
            CameraPermissionDenied(
              isPermanentlyDenied: permissionStatus.isPermanentlyDenied,
            ),
          );
        }
        return;
      }

      // Garante liberacao de qualquer controller anterior antes de recriar.
      final previousController = _controller;
      _controller = null;
      await previousController?.dispose();

      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        if (!isClosed) {
          emit(
            const CameraError('Nenhuma camera encontrada neste dispositivo.'),
          );
        }
        return;
      }

      final backCamera = cameras.firstWhere(
        (camera) => camera.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );

      final controller = CameraController(
        backCamera,
        ResolutionPreset.veryHigh,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );

      await controller.initialize();
      await controller.setFocusMode(FocusMode.auto);
      await controller.setExposureMode(ExposureMode.auto);
      await controller.setFlashMode(FlashMode.off);

      if (isClosed) {
        await controller.dispose();
        return;
      }

      _controller = controller;

      emit(
        CameraReady(
          controller: controller,
          flashMode: FlashMode.off,
        ),
      );

      await _startEdgeDetectionStream();
    } on CameraException catch (error) {
      if (!isClosed) {
        emit(
          CameraError(
            error.description ?? 'Nao foi possivel inicializar a camera.',
          ),
        );
      }
    } catch (error) {
      if (!isClosed) {
        emit(CameraError('Erro inesperado ao abrir a camera: $error'));
      }
    } finally {
      _isInitializing = false;
    }
  }

  /// Inicia a leitura controlada de frames para desenhar o contorno em tempo real.
  Future<void> _startEdgeDetectionStream() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized || _isStreaming) {
      return;
    }

    _isStreaming = true;
    await controller.startImageStream(_onCameraImage);
  }

  Future<void> _stopEdgeDetectionStream() async {
    final controller = _controller;
    if (controller == null || !_isStreaming) return;

    _isStreaming = false;
    if (controller.value.isStreamingImages) {
      await controller.stopImageStream();
    }
  }

  void _onCameraImage(CameraImage image) {
    final currentState = state;
    if (currentState is! CameraReady || currentState.isCapturing) return;
    if (_isDetectingFrame) return;

    final now = DateTime.now();
    if (now.difference(_lastFrameAnalyzedAt) < _frameInterval) return;

    if (image.planes.isEmpty) return;

    _isDetectingFrame = true;
    _lastFrameAnalyzedAt = now;

    // Copia apenas o plano Y (luminancia) antes de liberar o frame nativo da camera.
    final yPlane = image.planes.first;
    final lumaBytes = Uint8List.fromList(yPlane.bytes);
    final width = image.width;
    final height = image.height;
    final bytesPerRow = yPlane.bytesPerRow;
    final sensorOrientation = _controller?.description.sensorOrientation ?? 90;

    _detectEdgesUseCase
        .fromLumaFrame(
      lumaBytes: lumaBytes,
      width: width,
      height: height,
      bytesPerRow: bytesPerRow,
      sensorOrientation: sensorOrientation,
    )
        .then((detected) {
      if (isClosed) return;
      final latestState = state;
      if (latestState is! CameraReady || latestState.isCapturing) return;

      if (detected != null) {
        _missedFramesCount = 0;
        final smoothed = latestState.detectedQuad == null
            ? detected
            : latestState.detectedQuad!.smoothTowards(detected, alpha: 0.35);
        emit(latestState.copyWith(detectedQuad: smoothed));
      } else {
        _missedFramesCount++;
        if (_missedFramesCount >= _maxMissedFramesBeforeClear &&
            latestState.detectedQuad != null) {
          emit(latestState.copyWith(clearDetectedQuad: true));
        }
      }
    }).whenComplete(() {
      _isDetectingFrame = false;
    });
  }

  /// Alterna entre os modos de flash: Desligado -> Automatico -> Lanterna.
  Future<void> cycleFlashMode() async {
    final currentState = state;
    final controller = _controller;
    if (currentState is! CameraReady || controller == null) return;

    final nextMode = switch (currentState.flashMode) {
      FlashMode.off => FlashMode.auto,
      FlashMode.auto => FlashMode.torch,
      _ => FlashMode.off,
    };

    try {
      await controller.setFlashMode(nextMode);
      emit(currentState.copyWith(flashMode: nextMode));
    } catch (_) {
      // Alguns dispositivos nao suportam todos os modos de flash.
    }
  }

  /// Aplica foco e exposicao no ponto normalizado [0.0..1.0] tocado pelo usuario.
  Future<void> focusAtNormalizedPoint(Offset normalizedPoint) async {
    final currentState = state;
    final controller = _controller;
    if (currentState is! CameraReady || controller == null) return;

    final clamped = Offset(
      normalizedPoint.dx.clamp(0.0, 1.0),
      normalizedPoint.dy.clamp(0.0, 1.0),
    );

    try {
      if (controller.value.focusPointSupported) {
        await controller.setFocusPoint(clamped);
      }
      if (controller.value.exposurePointSupported) {
        await controller.setExposurePoint(clamped);
      }

      emit(currentState.copyWith(focusPoint: clamped));

      _focusIndicatorTimer?.cancel();
      _focusIndicatorTimer = Timer(const Duration(milliseconds: 900), () {
        if (isClosed) return;
        final latest = state;
        if (latest is CameraReady) {
          emit(latest.copyWith(clearFocusPoint: true));
        }
      });
    } catch (_) {
      // Ignora falhas de foco manual caso a camera esteja em transicao.
    }
  }

  /// Captura foto em alta resolucao, roda a deteccao hibrida ML Kit + OpenCV
  /// no arquivo salvo e prepara a entidade ScannedPage para ajuste manual.
  Future<void> captureDocument() async {
    final currentState = state;
    final controller = _controller;
    if (currentState is! CameraReady ||
        controller == null ||
        currentState.isCapturing) {
      return;
    }

    emit(currentState.copyWith(isCapturing: true));

    try {
      // Pausa o stream antes de disparar o obturador para evitar travamentos no Camera2.
      await _stopEdgeDetectionStream();

      final capturedXFile = await controller.takePicture();
      final savedPath = await _tempFileManager.createTempImagePath(
        prefix: 'raw_capture',
      );
      await File(capturedXFile.path).copy(savedPath);
      await _tempFileManager.deleteFileIfExists(capturedXFile.path);

      DocumentQuad detectedQuad;
      try {
        detectedQuad = await _detectEdgesUseCase.fromFile(savedPath);
      } catch (_) {
        // Se a deteccao no arquivo falhar, reaproveita o contorno do preview ou fallback.
        detectedQuad =
            currentState.detectedQuad ?? DocumentQuad.defaultFallback;
      }

      final page = ScannedPage(
        id: _uuid.v4(),
        originalImagePath: savedPath,
        quad: detectedQuad,
        createdAt: DateTime.now(),
      );

      final readyReset = currentState.copyWith(isCapturing: false);
      emit(
        CameraCaptureSuccess(
          page: page,
          previousReadyState: readyReset,
        ),
      );
    } catch (error) {
      emit(currentState.copyWith(isCapturing: false));
      await _startEdgeDetectionStream();
      emit(CameraError('Falha ao capturar o documento: $error'));
    }
  }

  /// Restaura o estado pronto e retoma o stream apos retornar da tela de ajuste.
  /// Se [discardedImagePath] for informado (usuario optou por refazer a foto),
  /// remove imediatamente o arquivo temporario para evitar acumulo no cache.
  Future<void> resumeAfterCapture({String? discardedImagePath}) async {
    if (discardedImagePath != null) {
      await _tempFileManager.deleteFileIfExists(discardedImagePath);
    }
    if (isClosed) return;

    final currentState = state;
    if (currentState is CameraCaptureSuccess) {
      emit(currentState.previousReadyState);
      await _startEdgeDetectionStream();
      return;
    }
    if (currentState is CameraReady) {
      await _startEdgeDetectionStream();
    }
  }

  /// Libera a camera quando o app vai para segundo plano.
  /// Emite estado de transicao antes do dispose para evitar que CameraPreview
  /// reconstrua com um CameraController ja descartado.
  Future<void> pauseCamera() async {
    _focusIndicatorTimer?.cancel();
    await _stopEdgeDetectionStream();

    final controller = _controller;
    _controller = null;

    if (!isClosed &&
        (state is CameraReady || state is CameraCaptureSuccess)) {
      emit(const CameraInitial());
    }

    await controller?.dispose();
  }

  @override
  Future<void> close() async {
    _focusIndicatorTimer?.cancel();
    await pauseCamera();
    return super.close();
  }
}
