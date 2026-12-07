import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scanner_app/features/document_processing/domain/entities/image_filter_mode.dart';
import 'package:scanner_app/features/export/presentation/cubit/session_cubit.dart';
import 'package:scanner_app/features/export/presentation/cubit/session_state.dart';
import 'package:scanner_app/features/export/presentation/widgets/export_options_sheet.dart';
import 'package:scanner_app/features/export/presentation/widgets/page_thumbnail_strip.dart';
import 'package:scanner_app/features/scanner/domain/entities/scanned_page.dart';

/// Tela da Etapa 3: revisao multipagina, renomeacao, adicao/remocao de paginas,
/// exportacao para PDF/JPG/PNG e compartilhamento nativo.
class DocumentReviewPage extends StatelessWidget {
  const DocumentReviewPage({
    super.key,
    required this.onNeuralScan,
    required this.onAddAnotherPage,
    required this.onImportFromGallery,
    required this.onEditPageFilter,
  });

  final VoidCallback onNeuralScan;
  final VoidCallback onAddAnotherPage;
  final VoidCallback onImportFromGallery;
  final ValueChanged<ScannedPage> onEditPageFilter;

  Future<void> _openExportSheet(
    BuildContext context,
    SessionState state,
  ) async {
    final submission = await showModalBottomSheet<ExportSheetSubmission>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF18181A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => ExportOptionsSheet(
        initialDocumentName: state.documentName,
        pageCount: state.pages.length,
      ),
    );

    if (submission == null || !context.mounted) return;

    await context.read<SessionCubit>().exportDocument(
          submission.config,
          shareAfterExport: submission.shareAfterExport,
        );
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<SessionCubit, SessionState>(
      listenWhen: (prev, curr) =>
          prev.statusMessage != curr.statusMessage ||
          prev.errorMessage != curr.errorMessage,
      listener: (context, state) {
        final message = state.errorMessage ?? state.statusMessage;
        if (message == null) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: state.errorMessage != null
                ? Colors.redAccent.shade700
                : const Color(0xFF009B6D),
          ),
        );
      },
      builder: (context, state) {
        final cubit = context.read<SessionCubit>();
        final activePage = state.selectedPage;

        return Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: Text(
              state.documentName,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              if (state.pages.length > 1)
                IconButton(
                  tooltip: 'Aplicar Magico Pro em todas as paginas',
                  icon: const Icon(
                    Icons.auto_awesome,
                    color: Color(0xFF00E5A0),
                  ),
                  onPressed: state.isBusy
                      ? null
                      : () => cubit.applyFilterToAllPages(
                            ImageFilterMode.proEnhance,
                          ),
                ),
              if (state.hasPages)
                IconButton(
                  tooltip: 'Importar imagens da galeria',
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  onPressed: state.isBusy ? null : onImportFromGallery,
                ),
              if (activePage != null)
                IconButton(
                  tooltip: 'Remover pagina',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: state.isBusy
                      ? null
                      : () => cubit.removePage(state.selectedIndex),
                ),
            ],
          ),
          body: Stack(
            children: [
              if (!state.hasPages)
                _EmptySessionView(
                  onNeuralScan: onNeuralScan,
                  isBusy: state.isBusy,
                )
              else
                Column(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: InteractiveViewer(
                          minScale: 1.0,
                          maxScale: 4.0,
                          child: Center(
                            child: Image.file(
                              File(activePage!.displayImagePath),
                              key: ValueKey(activePage.displayImagePath),
                              fit: BoxFit.contain,
                            ),
                          ),
                        ),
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
                            Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(16, 0, 16, 12),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      onPressed: state.isBusy
                                          ? null
                                          : () => onEditPageFilter(activePage),
                                      icon: const Icon(Icons.tune, size: 18),
                                      label: const Text('Ajustar'),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: Colors.white,
                                        side: const BorderSide(
                                          color: Colors.white24,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 10,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Builder(
                                      builder: (_) {
                                        final isMagicProActive =
                                            activePage.filterMode ==
                                                ImageFilterMode.proEnhance;
                                        return OutlinedButton.icon(
                                          onPressed: state.isBusy
                                              ? null
                                              : cubit
                                                  .toggleMagicProOnSelectedPage,
                                          icon: Icon(
                                            Icons.auto_awesome,
                                            size: 18,
                                            color: isMagicProActive
                                                ? Colors.black
                                                : const Color(0xFF00E5A0),
                                          ),
                                          label: const Text('Magico Pro'),
                                          style: OutlinedButton.styleFrom(
                                            backgroundColor: isMagicProActive
                                                ? const Color(0xFF00E5A0)
                                                : const Color(0xFF1C1C1E),
                                            foregroundColor: isMagicProActive
                                                ? Colors.black
                                                : Colors.white,
                                            side: BorderSide(
                                              color: isMagicProActive
                                                  ? const Color(0xFF00E5A0)
                                                  : const Color(0xFF00E5A0)
                                                      .withValues(alpha: 0.55),
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 10,
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            PageThumbnailStrip(
                              pages: state.pages,
                              selectedIndex: state.selectedIndex,
                              onSelectPage: cubit.selectPage,
                              onAddPage: onNeuralScan,
                            ),
                            const SizedBox(height: 12),
                            Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(16, 0, 16, 14),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      onPressed: state.isBusy
                                          ? null
                                          : () => _openExportSheet(
                                                context,
                                                state,
                                              ),
                                      icon: const Icon(Icons.save_alt),
                                      label: const Text('Exportar'),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: Colors.white,
                                        side: const BorderSide(
                                          color: Colors.white38,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 14,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: FilledButton.icon(
                                      onPressed: state.isBusy
                                          ? null
                                          : cubit.shareQuickPdf,
                                      icon: const Icon(Icons.share),
                                      label: const Text('Compartilhar PDF'),
                                      style: FilledButton.styleFrom(
                                        backgroundColor:
                                            const Color(0xFF00C288),
                                        foregroundColor: Colors.black,
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 14,
                                        ),
                                      ),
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
                ),
              if (state.isBusy)
                Container(
                  color: Colors.black54,
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(
                          color: Color(0xFF00E5A0),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          state.isImporting
                              ? (state.importTotal > 0
                                  ? 'Otimizando imagem ${state.importCurrent} de ${state.importTotal}...'
                                  : 'Importando imagens...')
                              : 'Gerando arquivo...',
                          style: const TextStyle(color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _EmptySessionView extends StatelessWidget {
  const _EmptySessionView({
    required this.onNeuralScan,
    required this.isBusy,
  });

  final VoidCallback onNeuralScan;
  final bool isBusy;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.document_scanner_outlined,
              color: Color(0xFF00E5A0),
              size: 64,
            ),
            const SizedBox(height: 16),
            const Text(
              'Nenhuma pagina escaneada ainda.',
              style: TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Escaneie um documento para corrigir a perspectiva, remover sombras e exportar em PDF ou imagem.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70, fontSize: 14),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: 268,
              child: FilledButton.icon(
                onPressed: isBusy ? null : onNeuralScan,
                icon: const Icon(Icons.document_scanner),
                label: const Text('Escanear Documento'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF00C288),
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 14,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
