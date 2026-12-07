import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:opencv_dart/opencv_dart.dart' as cv;
import 'package:scanner_app/core/error/exceptions.dart';
import 'package:scanner_app/features/document_processing/domain/entities/image_filter_mode.dart';
import 'package:scanner_app/features/document_processing/domain/entities/processing_request.dart';
import 'package:scanner_app/features/scanner/domain/entities/document_quad.dart';

/// Servico responsavel pelo pipeline OpenCV executado 100% fora da UI thread via Isolate.run.
/// Realiza:
/// 1) Protecao de memoria (downscale de entradas muito grandes);
/// 2) Correcao de perspectiva (homografia a partir dos 4 vertices);
/// 3) Rotacao opcional;
/// 4) Remocao de sombras, normalizacao de iluminacao e realce de texto conforme o filtro.
class OpenCvProcessorService {
  const OpenCvProcessorService();

  /// Processa a imagem em Isolate dedicado e retorna o caminho do arquivo otimizado.
  Future<String> processDocument(ProcessingRequest request) async {
    try {
      return await Isolate.run(() => _runOpenCvPipelineIsolate(request));
    } on ImageProcessingException {
      rethrow;
    } catch (error) {
      throw ImageProcessingException(
        'Falha ao processar a imagem no pipeline OpenCV.',
        error,
      );
    }
  }
}

/// Funcao top-level executada no Isolate secundario.
/// Todos os objetos nativos cv.Mat / cv.Vec* sao explicitamente liberados em try/finally.
String _runOpenCvPipelineIsolate(ProcessingRequest request) {
  cv.Mat? original;
  cv.Mat? working;
  cv.Mat? warped;
  cv.Mat? rotated;
  cv.Mat? enhanced;
  cv.VecI32? encodeParams;

  try {
    original = cv.imread(request.sourceImagePath, flags: cv.IMREAD_COLOR);
    if (original.isEmpty) {
      throw const ImageProcessingException(
        'Nao foi possivel ler a imagem original capturada.',
      );
    }

    // 1. Protecao anti-OOM: limita a entrada a um teto seguro antes de alocar matrizes extras.
    working = _downscaleIfNeeded(original, maxDimension: request.maxOutputDimension);

    // 2. Correcao de perspectiva (deskew / homografia) usando os 4 vertices normalizados.
    warped = _warpDocumentPerspective(
      source: working,
      quad: request.quad,
      maxOutputDimension: request.maxOutputDimension,
    );

    // 3. Rotacao opcional definida pelo usuario (multiplos de 90 graus).
    rotated = _applyRotation(warped, request.rotationDegrees);

    // 4. Remocao de sombras, normalizacao de contraste e realce de texto conforme filtro.
    enhanced = switch (request.filterMode) {
      ImageFilterMode.proEnhance => _applyProEnhance(
          rotated,
          maxOutputDimension: request.maxOutputDimension,
        ),
      ImageFilterMode.sharpDocumentBw => _applySharpDocumentBw(rotated),
      ImageFilterMode.cleanColor => _applyCleanColor(rotated),
      ImageFilterMode.grayscale => _applyGrayscaleEnhanced(rotated),
      ImageFilterMode.originalCorrected => _applySubtleSharpen(rotated),
    };

    // 5. Salva o resultado otimizado em disco (evitando trafegar Uint8List gigante).
    encodeParams = cv.VecI32.fromList([
      cv.IMWRITE_JPEG_QUALITY,
      request.jpegQuality.clamp(60, 100),
    ]);

    final saved = cv.imwrite(
      request.outputImagePath,
      enhanced,
      params: encodeParams,
    );

    if (!saved) {
      throw const ImageProcessingException(
        'Nao foi possivel salvar a imagem processada em disco.',
      );
    }

    return request.outputImagePath;
  } finally {
    encodeParams?.dispose();
    enhanced?.dispose();
    rotated?.dispose();
    warped?.dispose();
    working?.dispose();
    original?.dispose();
  }
}

/// Reduz a resolucao da matriz se o maior lado ultrapassar [maxDimension].
cv.Mat _downscaleIfNeeded(cv.Mat source, {required int maxDimension}) {
  final maxSide = math.max(source.cols, source.rows);
  if (maxSide <= maxDimension) {
    return source.clone();
  }

  final scale = maxDimension / maxSide;
  final targetW = math.max(1, (source.cols * scale).round());
  final targetH = math.max(1, (source.rows * scale).round());
  return cv.resize(source, (targetW, targetH), interpolation: cv.INTER_AREA);
}

/// Aplica homografia (warpPerspective) para "achatar" o documento em vista frontal.
cv.Mat _warpDocumentPerspective({
  required cv.Mat source,
  required DocumentQuad quad,
  required int maxOutputDimension,
}) {
  final imgW = source.cols.toDouble();
  final imgH = source.rows.toDouble();

  final tl = quad.topLeft.toPixels(imageWidth: imgW, imageHeight: imgH);
  final tr = quad.topRight.toPixels(imageWidth: imgW, imageHeight: imgH);
  final br = quad.bottomRight.toPixels(imageWidth: imgW, imageHeight: imgH);
  final bl = quad.bottomLeft.toPixels(imageWidth: imgW, imageHeight: imgH);

  // Calcula largura e altura reais preservando a proporcao natural do documento.
  final widthTop = _hypot(tr.px - tl.px, tr.py - tl.py);
  final widthBottom = _hypot(br.px - bl.px, br.py - bl.py);
  final heightLeft = _hypot(bl.px - tl.px, bl.py - tl.py);
  final heightRight = _hypot(br.px - tr.px, br.py - tr.py);

  var outW = math.max(widthTop, widthBottom).round();
  var outH = math.max(heightLeft, heightRight).round();

  // Garante dimensoes minimas validas e respeita o teto anti-OOM.
  outW = math.max(outW, 120);
  outH = math.max(outH, 120);

  final maxSide = math.max(outW, outH);
  if (maxSide > maxOutputDimension) {
    final scale = maxOutputDimension / maxSide;
    outW = math.max(120, (outW * scale).round());
    outH = math.max(120, (outH * scale).round());
  }

  cv.VecPoint2f? srcPoints;
  cv.VecPoint2f? dstPoints;
  cv.Mat? transformMatrix;

  try {
    srcPoints = cv.VecPoint2f.fromList([
      cv.Point2f(tl.px, tl.py),
      cv.Point2f(tr.px, tr.py),
      cv.Point2f(br.px, br.py),
      cv.Point2f(bl.px, bl.py),
    ]);

    dstPoints = cv.VecPoint2f.fromList([
      cv.Point2f(0, 0),
      cv.Point2f((outW - 1).toDouble(), 0),
      cv.Point2f((outW - 1).toDouble(), (outH - 1).toDouble()),
      cv.Point2f(0, (outH - 1).toDouble()),
    ]);

    transformMatrix = cv.getPerspectiveTransform2f(srcPoints, dstPoints);

    return cv.warpPerspective(
      source,
      transformMatrix,
      (outW, outH),
      flags: cv.INTER_CUBIC,
      borderMode: cv.BORDER_REPLICATE,
    );
  } finally {
    transformMatrix?.dispose();
    dstPoints?.dispose();
    srcPoints?.dispose();
  }
}

/// Rotaciona o documento em multiplos de 90 graus.
cv.Mat _applyRotation(cv.Mat source, int rotationDegrees) {
  final normalized = ((rotationDegrees % 360) + 360) % 360;
  return switch (normalized) {
    90 => cv.rotate(source, cv.ROTATE_90_CLOCKWISE),
    180 => cv.rotate(source, cv.ROTATE_180),
    270 => cv.rotate(source, cv.ROTATE_90_COUNTERCLOCKWISE),
    _ => source.clone(),
  };
}

/// Estima o mapa de iluminacao/sombras em baixa resolucao (max 240px) para capturar
/// apenas gradientes suaves de iluminacao e ignorar completamente letras e grades de tabelas
/// (eliminando halos ao redor de textos e linhas).
cv.Mat _removeShadowsFromSingleChannel(cv.Mat singleChannel) {
  cv.Mat? small;
  cv.Mat? kernel;
  cv.Mat? dilated;
  cv.Mat? medianBg;
  cv.Mat? smoothBg;
  cv.Mat? fullBg;

  try {
    final origW = singleChannel.cols;
    final origH = singleChannel.rows;
    final maxSide = math.max(origW, origH);

    // 1. Downscale para ~240px: reduz custo computacional e evita que linhas de tabelas
    // ou fontes grandes contaminem o mapa de iluminacao.
    const lowResCap = 240.0;
    final scale = math.min(1.0, lowResCap / math.max(1, maxSide));
    final smallW = math.max(16, (origW * scale).round());
    final smallH = math.max(16, (origH * scale).round());

    small = scale < 1.0
        ? cv.resize(
            singleChannel,
            (smallW, smallH),
            interpolation: cv.INTER_AREA,
          )
        : singleChannel.clone();

    // 2. Dilatacao + mediana + gaussiana ampla removem tracos escuros deixando so o papel/sombra.
    kernel = cv.getStructuringElement(cv.MORPH_ELLIPSE, (11, 11));
    dilated = cv.dilate(small, kernel);
    medianBg = cv.medianBlur(dilated, 21);
    smoothBg = cv.gaussianBlur(medianBg, (21, 21), 0);

    // 3. Upscale suave de volta a resolucao original e divisao fotometrica.
    fullBg = cv.resize(
      smoothBg,
      (origW, origH),
      interpolation: cv.INTER_CUBIC,
    );

    return cv.divide(singleChannel, fullBg, scale: 255.0);
  } finally {
    fullBg?.dispose();
    smoothBg?.dispose();
    medianBg?.dispose();
    dilated?.dispose();
    kernel?.dispose();
    small?.dispose();
  }
}

/// Calcula percentis de luminancia via amostra reduzida para white-point e black-point adaptativos.
({int blackPoint, int whitePoint}) _estimateAdaptiveToneBounds(
  cv.Mat singleChannel, {
  double lowPercentile = 0.015,
  double highPercentile = 0.86,
}) {
  cv.Mat? sample;
  try {
    final origW = singleChannel.cols;
    final origH = singleChannel.rows;
    final maxSide = math.max(origW, origH);
    final scale = math.min(1.0, 256.0 / math.max(1, maxSide));
    final sampleW = math.max(8, (origW * scale).round());
    final sampleH = math.max(8, (origH * scale).round());

    sample = scale < 1.0
        ? cv.resize(
            singleChannel,
            (sampleW, sampleH),
            interpolation: cv.INTER_AREA,
          )
        : singleChannel.clone();

    final data = sample.data;
    if (data.isEmpty) {
      return (blackPoint: 32, whitePoint: 230);
    }

    final hist = List<int>.filled(256, 0);
    for (int i = 0; i < data.length; i++) {
      hist[data[i]]++;
    }

    final total = data.length;
    final lowTarget = (total * lowPercentile).round();
    final highTarget = (total * highPercentile).round();

    var acc = 0;
    var pLow = 24;
    var pHigh = 232;
    var foundLow = false;

    for (int v = 0; v < 256; v++) {
      acc += hist[v];
      if (!foundLow && acc >= lowTarget) {
        pLow = v;
        foundLow = true;
      }
      if (acc >= highTarget) {
        pHigh = v;
        break;
      }
    }

    // Limites seguros: evita estourar paginas muito claras ou escurecer demais paginas escuras.
    final blackPoint = pLow.clamp(12, 88);
    final whitePoint = math.max(blackPoint + 70, pHigh.clamp(190, 242));
    return (blackPoint: blackPoint, whitePoint: whitePoint);
  } finally {
    sample?.dispose();
  }
}

/// Aplica curva tonal LUT 1D com white-point e black-point adaptativos:
/// - Empurra o tom real do papel para branco puro (255) sem gerar halos;
/// - Reforca cabecalhos, textos e linhas finas de tabela para maxima legibilidade.
cv.Mat _applyAdaptiveWhitePointLut(
  cv.Mat singleChannel, {
  double gamma = 1.10,
  double highPercentile = 0.86,
}) {
  final bounds = _estimateAdaptiveToneBounds(
    singleChannel,
    highPercentile: highPercentile,
  );

  final blackPoint = bounds.blackPoint.toDouble();
  final whitePoint = bounds.whitePoint.toDouble();
  final span = math.max(1.0, whitePoint - blackPoint);

  final table = Uint8List(256);
  for (int i = 0; i < 256; i++) {
    if (i <= blackPoint) {
      table[i] = (i * 0.55).round().clamp(0, 255);
    } else if (i >= whitePoint) {
      table[i] = 255;
    } else {
      final normalized = (i - blackPoint) / span;
      final curved = math.pow(normalized, gamma).toDouble();
      table[i] = (curved * 255.0).round().clamp(0, 255);
    }
  }

  cv.Mat? lutMat;
  try {
    lutMat = cv.Mat.fromList(1, 256, cv.MatType.CV_8UC1, table);
    return cv.LUT(singleChannel, lutMat);
  } finally {
    lutMat?.dispose();
  }
}

/// Filtro "Documento Nitido (P&B)":
/// Remove sombras em baixa resolucao, normaliza white-point adaptativo
/// e aplica limiarizacao adaptativa gaussiana de alta precisao.
cv.Mat _applySharpDocumentBw(cv.Mat bgr) {
  cv.Mat? gray;
  cv.Mat? shadowFree;
  cv.Mat? whiteBalanced;
  cv.Mat? denoised;
  cv.Mat? sharpened;
  cv.Mat? binary;

  try {
    gray = cv.cvtColor(bgr, cv.COLOR_BGR2GRAY);
    shadowFree = _removeShadowsFromSingleChannel(gray);
    whiteBalanced = _applyAdaptiveWhitePointLut(
      shadowFree,
      gamma: 1.15,
      highPercentile: 0.84,
    );

    // Suavizacao leve antes do threshold evita ruido granular no fundo branco.
    denoised = cv.gaussianBlur(whiteBalanced, (3, 3), 0);
    sharpened = _unsharpMask(denoised, amount: 0.40, sigma: 1.0);

    final minSide = math.min(sharpened.cols, sharpened.rows);
    final blockSize = _ensureOdd((minSide * 0.022).round().clamp(19, 35));

    binary = cv.adaptiveThreshold(
      sharpened,
      255,
      cv.ADAPTIVE_THRESH_GAUSSIAN_C,
      cv.THRESH_BINARY,
      blockSize,
      14,
    );

    return binary.clone();
  } finally {
    binary?.dispose();
    sharpened?.dispose();
    denoised?.dispose();
    whiteBalanced?.dispose();
    shadowFree?.dispose();
    gray?.dispose();
  }
}

/// Filtro "Colorido Limpo":
/// Atua no espaco de cor LAB sem CLAHE (zero halos em tabelas e grades),
/// usando iluminacao em baixa resolucao + white-point adaptativo no canal L.
cv.Mat _applyCleanColor(cv.Mat bgr) {
  cv.Mat? lab;
  cv.VecMat? channels;
  cv.Mat? shadowFreeL;
  cv.Mat? cleanL;
  cv.VecMat? mergedChannels;
  cv.Mat? mergedLab;
  cv.Mat? cleanBgr;

  try {
    lab = cv.cvtColor(bgr, cv.COLOR_BGR2Lab);
    channels = cv.split(lab);

    shadowFreeL = _removeShadowsFromSingleChannel(channels[0]);
    cleanL = _applyAdaptiveWhitePointLut(
      shadowFreeL,
      gamma: 1.08,
      highPercentile: 0.86,
    );

    mergedChannels = cv.VecMat.fromList([
      cleanL,
      channels[1],
      channels[2],
    ]);
    mergedLab = cv.merge(mergedChannels);
    cleanBgr = cv.cvtColor(mergedLab, cv.COLOR_Lab2BGR);

    return _unsharpMask(cleanBgr, amount: 0.30, sigma: 1.0);
  } finally {
    cleanBgr?.dispose();
    mergedLab?.dispose();
    mergedChannels?.dispose();
    cleanL?.dispose();
    shadowFreeL?.dispose();
    channels?.dispose();
    lab?.dispose();
  }
}

/// Filtro "Escala de Cinza":
/// Remove sombras em baixa resolucao e aplica white-point adaptativo sem CLAHE.
cv.Mat _applyGrayscaleEnhanced(cv.Mat bgr) {
  cv.Mat? gray;
  cv.Mat? shadowFree;
  cv.Mat? cleanGray;

  try {
    gray = cv.cvtColor(bgr, cv.COLOR_BGR2GRAY);
    shadowFree = _removeShadowsFromSingleChannel(gray);
    cleanGray = _applyAdaptiveWhitePointLut(
      shadowFree,
      gamma: 1.12,
      highPercentile: 0.86,
    );
    return _unsharpMask(cleanGray, amount: 0.32, sigma: 1.0);
  } finally {
    cleanGray?.dispose();
    shadowFree?.dispose();
    gray?.dispose();
  }
}

/// Filtro "Melhoramento Pro":
/// Pipeline adaptativo de alta resolucao sem CLAHE (zero halos em tabelas):
/// 1) Upscale Lanczos4 controlado se o documento recortado tiver baixa resolucao;
/// 2) Remocao de sombras em baixa resolucao no canal de luminancia (LAB);
/// 3) Medicao de nitidez (variancia do Laplaciano) para calibrar a recuperacao;
/// 4) Filtragem bilateral (remove ruido preservando bordas das letras e linhas);
/// 5) Unsharp Masking multi-escala (recupera palavras, cabecalhos e letras borradas);
/// 6) White-point adaptativo (papel branco puro + tinta escura e nitida).
cv.Mat _applyProEnhance(
  cv.Mat bgr, {
  required int maxOutputDimension,
}) {
  cv.Mat? working;
  cv.Mat? lab;
  cv.VecMat? channels;
  cv.Mat? shadowFreeL;
  cv.Mat? denoisedL;
  cv.Mat? deblurredMedium;
  cv.Mat? deblurredFine;
  cv.Mat? tonedL;
  cv.VecMat? mergedChannels;
  cv.Mat? mergedLab;

  try {
    // 1. Upscale suave via Lanczos4 se a imagem recortada estiver abaixo de 1800px.
    final maxSide = math.max(bgr.cols, bgr.rows);
    if (maxSide > 0 && maxSide < 1800) {
      final targetCap = math.min(1800, maxOutputDimension);
      final scale = math.min(1.6, targetCap / maxSide);
      if (scale > 1.05) {
        final targetW = math.max(1, (bgr.cols * scale).round());
        final targetH = math.max(1, (bgr.rows * scale).round());
        working = cv.resize(
          bgr,
          (targetW, targetH),
          interpolation: cv.INTER_LANCZOS4,
        );
      } else {
        working = bgr.clone();
      }
    } else {
      working = bgr.clone();
    }

    // 2. Separa luminancia (L) e cromaticidade (A, B) preservando cores de carimbos/assinaturas.
    lab = cv.cvtColor(working, cv.COLOR_BGR2Lab);
    channels = cv.split(lab);

    shadowFreeL = _removeShadowsFromSingleChannel(channels[0]);

    // 3. Analisa nivel de desfoque via variancia do Laplaciano no canal L.
    final sharpnessVariance = _estimateSharpnessVariance(shadowFreeL);

    final double amountMedium;
    final double amountFine;
    if (sharpnessVariance < 120.0) {
      // Imagem visivelmente desfocada/borrada: recuperacao mais intensa.
      amountMedium = 0.50;
      amountFine = 0.90;
    } else if (sharpnessVariance < 320.0) {
      // Desfoque leve/moderado: recuperacao equilibrada.
      amountMedium = 0.34;
      amountFine = 0.65;
    } else {
      // Imagem ja relativamente nitida: acabamento fino sem halos.
      amountMedium = 0.18;
      amountFine = 0.42;
    }

    // 4. Reducao de ruido preservando as bordas das letras e linhas de tabela.
    denoisedL = cv.bilateralFilter(shadowFreeL, 5, 30.0, 30.0);

    // 5. Recuperacao multi-escala de letras e palavras desfocadas (sem CLAHE).
    deblurredMedium = _unsharpMask(
      denoisedL,
      amount: amountMedium,
      sigma: 1.8,
    );
    deblurredFine = _unsharpMask(
      deblurredMedium,
      amount: amountFine,
      sigma: 0.85,
    );

    // 6. White-point adaptativo: papel branco limpo e textos/cabecalhos bem escuros.
    tonedL = _applyAdaptiveWhitePointLut(
      deblurredFine,
      gamma: 1.15,
      highPercentile: 0.85,
    );

    mergedChannels = cv.VecMat.fromList([
      tonedL,
      channels[1],
      channels[2],
    ]);
    mergedLab = cv.merge(mergedChannels);
    return cv.cvtColor(mergedLab, cv.COLOR_Lab2BGR);
  } finally {
    mergedLab?.dispose();
    mergedChannels?.dispose();
    tonedL?.dispose();
    deblurredFine?.dispose();
    deblurredMedium?.dispose();
    denoisedL?.dispose();
    shadowFreeL?.dispose();
    channels?.dispose();
    lab?.dispose();
    working?.dispose();
  }
}

/// Estima a nitidez de um canal 8-bit atraves da variancia do operador Laplaciano.
/// Valores menores indicam imagem mais desfocada/borrada.
double _estimateSharpnessVariance(cv.Mat singleChannel) {
  cv.Mat? lap;
  try {
    lap = cv.laplacian(singleChannel, cv.MatType.CV_64FC1.value, ksize: 3);
    final (_, stddev) = cv.meanStdDev(lap);
    final sd = stddev.val1;
    return sd * sd;
  } finally {
    lap?.dispose();
  }
}

/// Filtro "Original Corrigido":
/// Mantem as cores naturais aplicando apenas leve nitidez para compensar o warp.
cv.Mat _applySubtleSharpen(cv.Mat bgr) {
  return _unsharpMask(bgr, amount: 0.25, sigma: 1.0);
}

/// Realce de nitidez de texto via Unsharp Masking: img * (1 + amount) - blur * amount.
cv.Mat _unsharpMask(
  cv.Mat source, {
  required double amount,
  required double sigma,
}) {
  cv.Mat? blurred;
  try {
    blurred = cv.gaussianBlur(source, (0, 0), sigma);
    return cv.addWeighted(source, 1.0 + amount, blurred, -amount, 0.0);
  } finally {
    blurred?.dispose();
  }
}

double _hypot(double dx, double dy) => math.sqrt(dx * dx + dy * dy);

int _ensureOdd(int value) => value.isEven ? value + 1 : value;
