/// Modos de otimizacao visual aplicados pelo pipeline OpenCV na Etapa 2.
enum ImageFilterMode {
  proEnhance(
    label: 'Melhoramento Pro',
    description:
        'Analise adaptativa de nitidez, recuperacao de texto desfocado e alta resolucao.',
  ),
  sharpDocumentBw(
    label: 'Documento Nitido (P&B)',
    description: 'Alto contraste e fundo branco limpo para leitura e impressao.',
  ),
  cleanColor(
    label: 'Colorido Limpo',
    description: 'Remove sombras mantendo carimbos, assinaturas e graficos coloridos.',
  ),
  originalCorrected(
    label: 'Original Corrigido',
    description: 'Apenas recorte de perspectiva mantendo as cores originais da foto.',
  ),
  grayscale(
    label: 'Escala de Cinza',
    description: 'Tons de cinza equilibrados com realce local de contraste.',
  );

  const ImageFilterMode({
    required this.label,
    required this.description,
  });

  final String label;
  final String description;
}
