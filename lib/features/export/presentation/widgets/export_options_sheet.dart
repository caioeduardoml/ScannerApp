import 'package:flutter/material.dart';
import 'package:scanner_app/features/export/domain/entities/export_config.dart';

/// Resultado devolvido pelo modal de configuracao de exportacao.
typedef ExportSheetSubmission = ({
  ExportConfig config,
  bool shareAfterExport,
});

/// BottomSheet para renomear o documento e escolher formato (PDF, JPG ou PNG).
class ExportOptionsSheet extends StatefulWidget {
  const ExportOptionsSheet({
    super.key,
    required this.initialDocumentName,
    required this.pageCount,
  });

  final String initialDocumentName;
  final int pageCount;

  @override
  State<ExportOptionsSheet> createState() => _ExportOptionsSheetState();
}

class _ExportOptionsSheetState extends State<ExportOptionsSheet> {
  late final TextEditingController _nameController;
  ExportFormat _selectedFormat = ExportFormat.pdf;
  PdfPagePreset _selectedPreset = PdfPagePreset.a4;
  double _jpegQuality = 88;
  bool _saveToGallery = true;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialDocumentName);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _submit({required bool shareAfterExport}) {
    final config = ExportConfig(
      documentName: _nameController.text.trim().isEmpty
          ? widget.initialDocumentName
          : _nameController.text.trim(),
      format: _selectedFormat,
      jpegQuality: _jpegQuality.round(),
      pdfPagePreset: _selectedPreset,
      saveToGallery: _selectedFormat != ExportFormat.pdf && _saveToGallery,
    );

    Navigator.of(context).pop<ExportSheetSubmission>(
      (config: config, shareAfterExport: shareAfterExport),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, bottomInset + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Exportar Documento (${widget.pageCount} ${widget.pageCount == 1 ? 'pagina' : 'paginas'})',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _nameController,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(
                labelText: 'Nome do arquivo',
                labelStyle: TextStyle(color: Colors.white70),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Formato',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 8),
            SegmentedButton<ExportFormat>(
              segments: ExportFormat.values
                  .map(
                    (format) => ButtonSegment<ExportFormat>(
                      value: format,
                      label: Text(format.label),
                    ),
                  )
                  .toList(growable: false),
              selected: {_selectedFormat},
              onSelectionChanged: (selection) {
                setState(() => _selectedFormat = selection.first);
              },
            ),
            if (_selectedFormat == ExportFormat.pdf) ...[
              const SizedBox(height: 16),
              const Text(
                'Tamanho da pagina PDF',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 8),
              SegmentedButton<PdfPagePreset>(
                segments: const [
                  ButtonSegment(value: PdfPagePreset.a4, label: Text('A4')),
                  ButtonSegment(
                    value: PdfPagePreset.letter,
                    label: Text('Carta'),
                  ),
                  ButtonSegment(
                    value: PdfPagePreset.fitImage,
                    label: Text('Original'),
                  ),
                ],
                selected: {_selectedPreset},
                onSelectionChanged: (selection) {
                  setState(() => _selectedPreset = selection.first);
                },
              ),
            ],
            if (_selectedFormat != ExportFormat.png) ...[
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Qualidade de compressao',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                  Text(
                    '${_jpegQuality.round()}%',
                    style: const TextStyle(
                      color: Color(0xFF00E5A0),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              Slider(
                value: _jpegQuality,
                min: 60,
                max: 100,
                divisions: 8,
                activeColor: const Color(0xFF00E5A0),
                onChanged: (value) => setState(() => _jpegQuality = value),
              ),
            ],
            if (_selectedFormat != ExportFormat.pdf)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Salvar tambem na Galeria',
                  style: TextStyle(color: Colors.white, fontSize: 14),
                ),
                value: _saveToGallery,
                activeThumbColor: const Color(0xFF00E5A0),
                onChanged: (value) => setState(() => _saveToGallery = value),
              ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _submit(shareAfterExport: false),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white38),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: const Text('Apenas Salvar'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () => _submit(shareAfterExport: true),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF00C288),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: const Text('Salvar e Compartilhar'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
