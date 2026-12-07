import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scanner_app/features/scanner/domain/entities/document_point.dart';
import 'package:scanner_app/features/scanner/domain/entities/scanned_page.dart';
import 'package:scanner_app/features/scanner/presentation/cubit/corner_adjustment_cubit.dart';
import 'package:scanner_app/features/scanner/presentation/cubit/corner_adjustment_state.dart';
import 'package:scanner_app/features/scanner/presentation/widgets/document_overlay_painter.dart';
import 'package:scanner_app/features/scanner/presentation/widgets/draggable_corner_handle.dart';

/// Tela de ajuste fino dos 4 vertices apos a captura da foto.
/// Mapeia com precisao o Rect real da imagem renderizada (BoxFit.contain)
/// para coordenadas normalizadas [0.0, 1.0].
class CornerAdjustmentPage extends StatefulWidget {
  const CornerAdjustmentPage({
    super.key,
    required this.page,
    required this.onConfirm,
  });

  final ScannedPage page;
  final ValueChanged<ScannedPage> onConfirm;

  @override
  State<CornerAdjustmentPage> createState() => _CornerAdjustmentPageState();
}

class _CornerAdjustmentPageState extends State<CornerAdjustmentPage> {
  Size? _decodedImageSize;

  @override
  void initState() {
    super.initState();
    _loadImageDimensions();
  }

  Future<void> _loadImageDimensions() async {
    final file = File(widget.page.originalImagePath);
    if (!await file.exists()) return;

    final bytes = await file.readAsBytes();
    final completer = Completer<ui.Image>();
    ui.decodeImageFromList(bytes, completer.complete);
    final image = await completer.future;

    if (!mounted) {
      image.dispose();
      return;
    }

    setState(() {
      _decodedImageSize = Size(
        image.width.toDouble(),
        image.height.toDouble(),
      );
    });
    image.dispose();
  }

  /// Calcula o retangulo exato ocupado pela imagem dentro do container (BoxFit.contain).
  Rect _calculateFittedImageRect(Size containerSize, Size imageSize) {
    final fitted = applyBoxFit(BoxFit.contain, imageSize, containerSize);
    final destSize = fitted.destination;
    final dx = (containerSize.width - destSize.width) / 2.0;
    final dy = (containerSize.height - destSize.height) / 2.0;
    return Offset(dx, dy) & destSize;
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => CornerAdjustmentCubit(initialPage: widget.page),
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: const Text('Ajustar Bordas'),
          actions: [
            Builder(
              builder: (innerContext) {
                return IconButton(
                  tooltip: 'Selecionar imagem inteira',
                  icon: const Icon(Icons.crop_free),
                  onPressed: () {
                    innerContext.read<CornerAdjustmentCubit>().selectFullFrame();
                  },
                );
              },
            ),
            Builder(
              builder: (innerContext) {
                return IconButton(
                  tooltip: 'Restaurar deteccao automatica',
                  icon: const Icon(Icons.refresh),
                  onPressed: () {
                    innerContext
                        .read<CornerAdjustmentCubit>()
                        .resetToDetectedQuad();
                  },
                );
              },
            ),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: _decodedImageSize == null
                    ? const Center(child: CircularProgressIndicator())
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          final containerSize = Size(
                            constraints.maxWidth,
                            constraints.maxHeight,
                          );
                          final imageRect = _calculateFittedImageRect(
                            containerSize,
                            _decodedImageSize!,
                          );

                          return BlocBuilder<CornerAdjustmentCubit,
                              CornerAdjustmentState>(
                            builder: (context, state) {
                              final corners = state.currentQuad.corners;
                              final cubit =
                                  context.read<CornerAdjustmentCubit>();

                              return Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Positioned.fromRect(
                                    rect: imageRect,
                                    child: Image.file(
                                      File(state.page.originalImagePath),
                                      fit: BoxFit.fill,
                                      filterQuality: FilterQuality.medium,
                                    ),
                                  ),
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: CustomPaint(
                                        painter: DocumentOverlayPainter(
                                          imageBounds: imageRect,
                                          quad: state.currentQuad,
                                          strokeColor: state.canConfirm
                                              ? const Color(0xFF00E5A0)
                                              : Colors.orangeAccent,
                                        ),
                                      ),
                                    ),
                                  ),
                                  for (int i = 0; i < 4; i++)
                                    DraggableCornerHandle(
                                      position: Offset(
                                        imageRect.left +
                                            corners[i].x * imageRect.width,
                                        imageRect.top +
                                            corners[i].y * imageRect.height,
                                      ),
                                      isActive: state.activeCornerIndex == i,
                                      onPanStart: () =>
                                          cubit.startDraggingCorner(i),
                                      onPanUpdate: (delta) {
                                        final currentOffset = Offset(
                                          imageRect.left +
                                              corners[i].x * imageRect.width,
                                          imageRect.top +
                                              corners[i].y * imageRect.height,
                                        );
                                        final updated = currentOffset + delta;
                                        final normX = ((updated.dx -
                                                    imageRect.left) /
                                                imageRect.width)
                                            .clamp(0.0, 1.0);
                                        final normY = ((updated.dy -
                                                    imageRect.top) /
                                                imageRect.height)
                                            .clamp(0.0, 1.0);
                                        cubit.updateCorner(
                                          i,
                                          DocumentPoint(x: normX, y: normY),
                                        );
                                      },
                                      onPanEnd: cubit.endDraggingCorner,
                                    ),
                                ],
                              );
                            },
                          );
                        },
                      ),
              ),
            ),
            _CornerAdjustmentBottomBar(onConfirm: widget.onConfirm),
          ],
        ),
      ),
    );
  }
}

class _CornerAdjustmentBottomBar extends StatelessWidget {
  const _CornerAdjustmentBottomBar({required this.onConfirm});

  final ValueChanged<ScannedPage> onConfirm;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        color: const Color(0xFF121212),
        child: BlocBuilder<CornerAdjustmentCubit, CornerAdjustmentState>(
          builder: (context, state) {
            return Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white38),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: const Text('Refazer Foto'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed:
                        state.canConfirm ? () => onConfirm(state.page) : null,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF00C288),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: const Text('Confirmar Recorte'),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
