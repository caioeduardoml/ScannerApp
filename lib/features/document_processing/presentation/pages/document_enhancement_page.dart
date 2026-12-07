import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scanner_app/features/document_processing/presentation/cubit/processing_cubit.dart';
import 'package:scanner_app/features/document_processing/presentation/cubit/processing_state.dart';
import 'package:scanner_app/features/document_processing/presentation/widgets/filter_selector_bar.dart';
import 'package:scanner_app/features/scanner/domain/entities/scanned_page.dart';

/// Tela da Etapa 2: visualizacao com zoom do documento corrigido,
/// selecao rapida de filtros OpenCV e rotacao antes de enviar para exportacao.
class DocumentEnhancementPage extends StatefulWidget {
  const DocumentEnhancementPage({
    super.key,
    required this.onPageApproved,
    this.cancelButtonLabel = 'Voltar ao Recorte',
  });

  /// Callback acionado quando o usuario aprova a pagina processada
  /// (ponto de entrada para a Etapa 3 - Sessao Multipagina e Exportacao).
  final ValueChanged<ScannedPage> onPageApproved;

  /// Texto exibido no botao secundario de retorno.
  final String cancelButtonLabel;

  @override
  State<DocumentEnhancementPage> createState() =>
      _DocumentEnhancementPageState();
}

class _DocumentEnhancementPageState extends State<DocumentEnhancementPage> {
  @override
  void initState() {
    super.initState();
    context.read<ProcessingCubit>().processInitial();
  }

  Future<void> _handleConfirm(BuildContext context, ScannedPage page) async {
    await context.read<ProcessingCubit>().cleanupUnusedVariants();
    if (!context.mounted) return;
    widget.onPageApproved(page);
  }

  Future<void> _handleCancel(BuildContext context) async {
    await context.read<ProcessingCubit>().cleanupOnCancel();
    if (!context.mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (!context.read<ProcessingCubit>().state.isProcessing) {
          _handleCancel(context);
        }
      },
      child: Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Otimizar Documento'),
        actions: [
          BlocSelector<ProcessingCubit, ProcessingState, bool>(
            selector: (state) => state.isProcessing,
            builder: (context, isProcessing) {
              return IconButton(
                tooltip: 'Girar 90 graus',
                icon: const Icon(Icons.rotate_right),
                onPressed: isProcessing
                    ? null
                    : () => context.read<ProcessingCubit>().rotateClockwise(),
              );
            },
          ),
        ],
      ),
      body: BlocBuilder<ProcessingCubit, ProcessingState>(
        builder: (context, state) {
          final cubit = context.read<ProcessingCubit>();
          final displayPath = state.page.displayImagePath;

          return Column(
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: InteractiveViewer(
                        minScale: 1.0,
                        maxScale: 4.0,
                        child: Center(
                          child: Image.file(
                            File(displayPath),
                            key: ValueKey(displayPath),
                            fit: BoxFit.contain,
                            filterQuality: FilterQuality.medium,
                          ),
                        ),
                      ),
                    ),
                    if (state.isProcessing)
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
                                'Otimizando imagem...',
                                style: TextStyle(color: Colors.white),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (state.errorMessage != null && !state.isProcessing)
                      Align(
                        alignment: Alignment.topCenter,
                        child: Container(
                          margin: const EdgeInsets.all(16),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.redAccent.shade700,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            state.errorMessage!,
                            style: const TextStyle(color: Colors.white),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Container(
                color: const Color(0xFF121212),
                padding: const EdgeInsets.only(top: 12),
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FilterSelectorBar(
                        selectedFilter: state.selectedFilter,
                        isBusy: state.isProcessing,
                        onFilterSelected: cubit.selectFilter,
                      ),
                      const SizedBox(height: 12),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                        child: Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: state.isProcessing
                                    ? null
                                    : () => _handleCancel(context),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  side: const BorderSide(color: Colors.white38),
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 14),
                                ),
                                child: Text(widget.cancelButtonLabel),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: FilledButton(
                                onPressed: state.canConfirm
                                    ? () => _handleConfirm(context, state.page)
                                    : null,
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF00C288),
                                  foregroundColor: Colors.black,
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 14),
                                ),
                                child: const Text('Usar Pagina'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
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
