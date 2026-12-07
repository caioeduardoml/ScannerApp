import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:scanner_app/features/scanner/domain/entities/scanned_page.dart';
import 'package:scanner_app/features/scanner/presentation/cubit/camera_cubit.dart';
import 'package:scanner_app/features/scanner/presentation/cubit/camera_state.dart';
import 'package:scanner_app/features/scanner/presentation/pages/corner_adjustment_page.dart';
import 'package:scanner_app/features/scanner/presentation/widgets/document_overlay_painter.dart';

/// Tela principal da Etapa 1: preview da camera, foco por toque,
/// deteccao de bordas em tempo real e transicao para ajuste manual.
class CameraCapturePage extends StatefulWidget {
  const CameraCapturePage({
    super.key,
    required this.onPageConfirmed,
  });

  /// Callback acionado quando o usuario confirma o recorte dos 4 vertices
  /// (ponto de entrada para a Etapa 2 - Pipeline OpenCV).
  final ValueChanged<ScannedPage> onPageConfirmed;

  @override
  State<CameraCapturePage> createState() => _CameraCapturePageState();
}

class _CameraCapturePageState extends State<CameraCapturePage>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    context.read<CameraCubit>().initializeCamera();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final cubit = context.read<CameraCubit>();
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      cubit.pauseCamera();
    } else if (state == AppLifecycleState.resumed) {
      cubit.initializeCamera();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _openCornerAdjustment(ScannedPage capturedPage) async {
    final cubit = context.read<CameraCubit>();

    final confirmedPage = await Navigator.of(context).push<ScannedPage>(
      MaterialPageRoute(
        builder: (_) => CornerAdjustmentPage(
          page: capturedPage,
          onConfirm: (page) => Navigator.of(context).pop(page),
        ),
      ),
    );

    if (!mounted) return;

    if (confirmedPage != null) {
      widget.onPageConfirmed(confirmedPage);
    } else {
      await cubit.resumeAfterCapture(
        discardedImagePath: capturedPage.originalImagePath,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<CameraCubit, CameraState>(
      listener: (context, state) {
        if (state is CameraCaptureSuccess) {
          _openCornerAdjustment(state.page);
        }
      },
      builder: (context, state) {
        return Scaffold(
          backgroundColor: Colors.black,
          body: switch (state) {
            CameraInitial() || CameraInitializing() => const Center(
                child: CircularProgressIndicator(color: Colors.white),
              ),
            CameraPermissionDenied(:final isPermanentlyDenied) =>
              _PermissionDeniedView(
                isPermanentlyDenied: isPermanentlyDenied,
                onRetry: () => context.read<CameraCubit>().initializeCamera(),
              ),
            CameraError(:final message) => _CameraErrorView(
                message: message,
                onRetry: () => context.read<CameraCubit>().initializeCamera(),
              ),
            CameraReady() => _CameraPreviewBody(readyState: state),
            CameraCaptureSuccess(:final previousReadyState) =>
              _CameraPreviewBody(readyState: previousReadyState),
          },
        );
      },
    );
  }
}

class _CameraPreviewBody extends StatelessWidget {
  const _CameraPreviewBody({required this.readyState});

  final CameraReady readyState;

  IconData _flashIcon(FlashMode mode) {
    return switch (mode) {
      FlashMode.auto => Icons.flash_auto,
      FlashMode.torch => Icons.flash_on,
      _ => Icons.flash_off,
    };
  }

  /// Calcula a proporcao do preview em modo retrato para manter
  /// CameraPreview, DocumentOverlayPainter e toque de foco alinhados.
  double _portraitAspectRatio(CameraController controller) {
    final rawRatio = controller.value.aspectRatio;
    if (rawRatio <= 0) return 3 / 4;
    return rawRatio > 1.0 ? 1.0 / rawRatio : rawRatio;
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<CameraCubit>();

    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  readyState.detectedQuad != null
                      ? 'Documento detectado'
                      : 'Enquadre o documento',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                IconButton(
                  tooltip: 'Alternar flash',
                  color: Colors.white,
                  icon: Icon(_flashIcon(readyState.flashMode)),
                  onPressed: cubit.cycleFlashMode,
                ),
              ],
            ),
          ),
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: _portraitAspectRatio(readyState.controller),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final previewSize = Size(
                      constraints.maxWidth,
                      constraints.maxHeight,
                    );
                    final previewBounds = Offset.zero & previewSize;

                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (details) {
                        final local = details.localPosition;
                        final normalized = Offset(
                          local.dx / previewSize.width,
                          local.dy / previewSize.height,
                        );
                        cubit.focusAtNormalizedPoint(normalized);
                      },
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          CameraPreview(readyState.controller),
                          IgnorePointer(
                            child: CustomPaint(
                              painter: DocumentOverlayPainter(
                                imageBounds: previewBounds,
                                quad: readyState.detectedQuad,
                                dimOutside: readyState.detectedQuad != null,
                                showGuideFrame: true,
                              ),
                            ),
                          ),
                          if (readyState.focusPoint != null)
                            Positioned(
                              left: readyState.focusPoint!.dx *
                                      previewSize.width -
                                  28,
                              top: readyState.focusPoint!.dy *
                                      previewSize.height -
                                  28,
                              child: IgnorePointer(
                                child: Container(
                                  width: 56,
                                  height: 56,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: const Color(0xFF00E5A0),
                                      width: 2,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (readyState.isCapturing)
                            Container(
                              color: Colors.black54,
                              child: const Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CircularProgressIndicator(
                                      color: Color(0xFF00E5A0),
                                    ),
                                    SizedBox(height: 12),
                                    Text(
                                      'Detectando bordas...',
                                      style: TextStyle(color: Colors.white),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Center(
              child: GestureDetector(
                onTap: readyState.isCapturing ? null : cubit.captureDocument,
                child: Container(
                  width: 74,
                  height: 74,
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 4),
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: readyState.isCapturing
                          ? Colors.grey
                          : const Color(0xFF00E5A0),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PermissionDeniedView extends StatelessWidget {
  const _PermissionDeniedView({
    required this.isPermanentlyDenied,
    required this.onRetry,
  });

  final bool isPermanentlyDenied;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.no_photography, color: Colors.white70, size: 56),
            const SizedBox(height: 16),
            const Text(
              'Permissao de camera necessaria para escanear documentos.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white, fontSize: 16),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: isPermanentlyDenied ? openAppSettings : onRetry,
              child: Text(
                isPermanentlyDenied
                    ? 'Abrir Configuracoes'
                    : 'Conceder Permissao',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CameraErrorView extends StatelessWidget {
  const _CameraErrorView({
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Colors.redAccent, size: 52),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 15),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: onRetry,
              child: const Text('Tentar Novamente'),
            ),
          ],
        ),
      ),
    );
  }
}
