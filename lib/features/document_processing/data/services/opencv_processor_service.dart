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

/// Estima a superficie fisica de iluminacao (mapa de luz/sombra) usando o algoritmo
/// Water-Filling (Jung et al., ACCV 2018) sobre uma grade reduzida de luminancia.
///
/// A agua flui das regioes mais claras (papel iluminado) para dentro dos vales escuros
/// (letras, linhas de tabela e blocos cinzas), preenchendo-os ate o nivel real do papel
/// ao redor sem criar halos nas bordas de tabelas ou cabecalhos.
Uint8List computeWaterFillingSurface(
  Uint8List grayPixels, {
  required int width,
  required int height,
  int floodIterations = 65,
  int settleIterations = 25,
  double eta = 0.22,
}) {
  final length = width * height;
  if (length == 0 || grayPixels.length < length) {
    return Uint8List(length);
  }

  // G: relevo original de luminancia; H: altura atual da superficie de agua (H >= G).
  final g = Float32List(length);
  var h = Float32List(length);
  var nextH = Float32List(length);

  var maxVal = 1.0;
  for (int i = 0; i < length; i++) {
    final v = grayPixels[i].toDouble();
    g[i] = v;
    h[i] = v;
    if (v > maxVal) maxVal = v;
  }

  // Fase 1 (Inundacao / Flooding): despeja agua com efusao controlada nos picos,
  // permitindo que a agua escoe para dentro de letras, grades e blocos cinzas.
  for (int iter = 0; iter < floodIterations; iter++) {
    final effuse = math.exp(-iter.toDouble() / 22.0) * 1.4;

    for (int y = 0; y < height; y++) {
      final rowOffset = y * width;
      final upOffset = (y > 0 ? y - 1 : 0) * width;
      final downOffset = (y < height - 1 ? y + 1 : height - 1) * width;

      for (int x = 0; x < width; x++) {
        final idx = rowOffset + x;
        final leftIdx = rowOffset + (x > 0 ? x - 1 : 0);
        final rightIdx = rowOffset + (x < width - 1 ? x + 1 : width - 1);

        final center = h[idx];
        final top = h[upOffset + x];
        final bottom = h[downOffset + x];
        final left = h[leftIdx];
        final right = h[rightIdx];

        // Fluxo de agua apenas dos vizinhos mais altos para o pixel atual (preenchimento de vales)
        // combinado com difusao suave do campo de iluminacao.
        final diffSum =
            (top - center) + (bottom - center) + (left - center) + (right - center);
        final peakDiff = math.max(0.0, maxVal - center);
        final inflow = effuse * (peakDiff / maxVal) * 4.0;

        final updated = center + eta * diffSum + inflow;
        final clamped = updated < g[idx] ? g[idx] : updated;
        nextH[idx] = clamped > 255.0 ? 255.0 : clamped;
      }
    }

    final tmp = h;
    h = nextH;
    nextH = tmp;
  }

  // Fase 2 (Acomodacao / Settling): estabiliza a superficie de agua sem nova chuva,
  // mantendo H >= G para preservar o gradiente real de sombra sem halos em tabelas.
  for (int iter = 0; iter < settleIterations; iter++) {
    for (int y = 0; y < height; y++) {
      final rowOffset = y * width;
      final upOffset = (y > 0 ? y - 1 : 0) * width;
      final downOffset = (y < height - 1 ? y + 1 : height - 1) * width;

      for (int x = 0; x < width; x++) {
        final idx = rowOffset + x;
        final leftIdx = rowOffset + (x > 0 ? x - 1 : 0);
        final rightIdx = rowOffset + (x < width - 1 ? x + 1 : width - 1);

        final center = h[idx];
        final avgNeighbors =
            (h[upOffset + x] + h[downOffset + x] + h[leftIdx] + h[rightIdx]) *
                0.25;
        final updated = center + (avgNeighbors - center) * (eta * 2.0);
        final clamped = updated < g[idx] ? g[idx] : updated;
        nextH[idx] = clamped > 255.0 ? 255.0 : clamped;
      }
    }

    final tmp = h;
    h = nextH;
    nextH = tmp;
  }

  final output = Uint8List(length);
  for (int i = 0; i < length; i++) {
    // Piso minimo de 16 evita divisao por zero ou estouro em bordas totalmente pretas.
    output[i] = h[i].round().clamp(16, 255);
  }
  return output;
}

/// Decomposicao Retinex via Water-Filling em baixa resolucao (~200px):
/// separa o mapa fisico de iluminacao/sombra da reflectancia do documento,
/// eliminando sombras grandes e dobras sem gerar halos em grades de tabelas.
cv.Mat _removeShadowsFromSingleChannel(cv.Mat singleChannel) {
  cv.Mat? small;
  cv.Mat? surfaceSmall;
  cv.Mat? smoothBg;
  cv.Mat? fullBg;

  try {
    final origW = singleChannel.cols;
    final origH = singleChannel.rows;
    final maxSide = math.max(origW, origH);

    // 1. Downscale para ~200px: garante execucao < 50ms em Dart puro e ignora tracos finos.
    const lowResCap = 200.0;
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

    // 2. Estima o mapa de iluminacao fisico com Water-Filling.
    final filledBytes = computeWaterFillingSurface(
      small.data,
      width: small.cols,
      height: small.rows,
    );
    surfaceSmall = cv.Mat.fromList(
      small.rows,
      small.cols,
      cv.MatType.CV_8UC1,
      filledBytes,
    );

    // 3. Suavizacao leve sub-pixel + upscale bilinear para a resolucao original.
    smoothBg = cv.gaussianBlur(surfaceSmall, (7, 7), 0);
    fullBg = cv.resize(
      smoothBg,
      (origW, origH),
      interpolation: cv.INTER_LINEAR,
    );

    // 4. Divisao Retinex: Reflectancia = Luminancia / MapaDeIluminacao * 255.
    return cv.divide(singleChannel, fullBg, scale: 255.0);
  } finally {
    fullBg?.dispose();
    smoothBg?.dispose();
    surfaceSmall?.dispose();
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

/// Filtro "Magico Pro" (Pipeline de 3 Camadas sem CLAHE, sem halos e sem serrilhado):
/// 1) Camada 0 - Mapa de iluminacao em baixa resolucao (192px) para remover sombras globais;
/// 2) Camadas 1 e 2 - Base morfologica (MORPH_CLOSE) alisada com bilateralFilter nos tons medios:
///    papel vira branco puro (255) e cabecalhos/blocos cinzas ficam lisos, uniformes e claros;
/// 3) Camada 3 - Contraste relativo de tinta (1 - L/morphBase) + Black-Hat:
///    recupera texto preto solido inclusive dentro de blocos cinzas escuros (ex.: Control Logic,
///    Passo 0..4) com bordas suaves anti-aliased e zero ruido no fundo branco.
cv.Mat _applyProEnhance(
  cv.Mat bgr, {
  required int maxOutputDimension,
}) {
  cv.Mat? working;
  cv.Mat? lab;
  cv.VecMat? channels;
  cv.Mat? shadowFreeL;
  cv.Mat? closeKernel;
  cv.Mat? morphBase;
  cv.Mat? smoothBase;
  cv.Mat? ratioL;
  cv.Mat? relativeInk;
  cv.Mat? blackHat;
  cv.Mat? strokesRaw;
  cv.Mat? strokesBoosted;
  cv.Mat? baseLifted;
  cv.Mat? composedL;
  cv.Mat? finalL;
  cv.Mat? neutralA;
  cv.Mat? neutralB;
  cv.Mat? paperMask;
  cv.Mat? cleanA;
  cv.Mat? cleanB;
  cv.VecMat? mergedChannels;
  cv.Mat? mergedLab;

  try {
    // 1. Upscale Lanczos4 controlado se a imagem recortada tiver baixa resolucao.
    final maxSide = math.max(bgr.cols, bgr.rows);
    if (maxSide > 0 && maxSide < 1800) {
      final targetCap = math.min(1800, maxOutputDimension);
      final scale = math.min(1.5, targetCap / maxSide);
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

    // 2. Separa luminancia (L) e cromaticidade (A, B) preservando carimbos/assinaturas.
    lab = cv.cvtColor(working, cv.COLOR_BGR2Lab);
    channels = cv.split(lab);

    // 3. Camada 0: remocao de sombra em baixa resolucao (192px, zero halos em tabelas).
    shadowFreeL = _removeShadowsFromSingleChannel(channels[0]);

    // 4. Medicao de nitidez (variancia do Laplaciano) para calibrar ganho dos tracos sem serrilhar.
    final sharpnessVariance = _estimateSharpnessVariance(shadowFreeL);
    final double strokeGain;
    if (sharpnessVariance < 120.0) {
      strokeGain = 2.15;
    } else if (sharpnessVariance < 320.0) {
      strokeGain = 1.90;
    } else {
      strokeGain = 1.70;
    }

    // 5. Base morfologica (MORPH_CLOSE fino): preenche letras/linhas mantendo bordas retas
    // nos blocos cinzas e cabecalhos da tabela (zero halo interno).
    final minSide = math.min(shadowFreeL.cols, shadowFreeL.rows);
    final kernelSize = _ensureOdd((minSide * 0.008).round().clamp(9, 15));
    closeKernel = cv.getStructuringElement(
      cv.MORPH_ELLIPSE,
      (kernelSize, kernelSize),
    );
    morphBase = cv.morphologyEx(shadowFreeL, cv.MORPH_CLOSE, closeKernel);

    // 6. Alisa a camada de base (tons medios dos cabecalhos cinzas) com bilateralFilter:
    // elimina granulacao/manchas em B9..B0 e Tensao DAC mantendo bordas retas nitidas.
    smoothBase = cv.bilateralFilter(morphBase, 9, 45.0, 45.0);

    // 7. Camada 3 (Tinta / Linhas): combina Black-Hat com contraste relativo (255 - L/morphBase).
    // O contraste relativo garante que letras sobre blocos cinzas escuros (Control Logic, Passo 0..4)
    // recebam o mesmo reforco de tinta preta que letras sobre o papel branco.
    ratioL = cv.divide(shadowFreeL, morphBase, scale: 255.0);
    relativeInk = cv.bitwiseNOT(ratioL);
    blackHat = cv.subtract(morphBase, shadowFreeL);
    strokesRaw = cv.max(relativeInk, blackHat);

    strokesBoosted = _applyStrokeBoostLut(
      strokesRaw,
      noiseFloor: 14,
      gain: strokeGain,
    );

    // 8. Camadas 1 e 2 (Papel Branco + Shadow Lift liso nos blocos cinzas/cabecalhos).
    final bounds = _estimateAdaptiveToneBounds(
      smoothBase,
      highPercentile: 0.78,
    );
    baseLifted = _applyThreeLayerBaseLut(
      smoothBase,
      whitePoint: bounds.whitePoint,
    );

    // 9. Composicao final das 3 camadas: reaplica tinta preta solida APOS clarear os blocos cinzas.
    composedL = cv.subtract(baseLifted, strokesBoosted);

    // 10. Acabamento anti-aliased muito sutil (sem ganho excessivo para evitar serrilhado).
    finalL = _unsharpMask(composedL, amount: 0.08, sigma: 0.9);

    // 11. Neutraliza amarelamento residual apenas no papel branco puro (L >= 244),
    // mantendo cores reais de carimbos, assinaturas e marcacoes coloridas.
    final (_, mask) = cv.threshold(finalL, 244, 255, cv.THRESH_BINARY);
    paperMask = mask;
    neutralA =
        cv.Mat.zeros(channels[1].rows, channels[1].cols, cv.MatType.CV_8UC1)
          ..setTo(cv.Scalar.all(128));
    neutralB =
        cv.Mat.zeros(channels[2].rows, channels[2].cols, cv.MatType.CV_8UC1)
          ..setTo(cv.Scalar.all(128));

    cleanA = channels[1].clone();
    cleanB = channels[2].clone();
    neutralA.copyTo(cleanA, mask: paperMask);
    neutralB.copyTo(cleanB, mask: paperMask);

    mergedChannels = cv.VecMat.fromList([
      finalL,
      cleanA,
      cleanB,
    ]);
    mergedLab = cv.merge(mergedChannels);
    return cv.cvtColor(mergedLab, cv.COLOR_Lab2BGR);
  } finally {
    mergedLab?.dispose();
    mergedChannels?.dispose();
    cleanB?.dispose();
    cleanA?.dispose();
    neutralB?.dispose();
    neutralA?.dispose();
    paperMask?.dispose();
    finalL?.dispose();
    composedL?.dispose();
    baseLifted?.dispose();
    strokesBoosted?.dispose();
    strokesRaw?.dispose();
    blackHat?.dispose();
    relativeInk?.dispose();
    ratioL?.dispose();
    smoothBase?.dispose();
    morphBase?.dispose();
    closeKernel?.dispose();
    shadowFreeL?.dispose();
    channels?.dispose();
    lab?.dispose();
    working?.dispose();
  }
}

/// LUT da Camada 1 + Camada 2 (Papel Branco + Shadow Lift liso em blocos cinzas/cabecalhos):
/// - Pixels >= whitePoint viram branco puro (255), eliminando textura e verso da folha;
/// - Blocos cinzas/sombreados recebem shadow lift suave para [168..255], preservando a
///   diferenciacao visual entre cabecalhos escuros e claros enquanto mantem alta legibilidade.
cv.Mat _applyThreeLayerBaseLut(
  cv.Mat smoothBase, {
  required int whitePoint,
}) {
  final wp = whitePoint.clamp(185, 238).toDouble();
  final table = Uint8List(256);

  for (int i = 0; i < 256; i++) {
    if (i >= wp) {
      table[i] = 255;
    } else if (i <= 20) {
      table[i] = 168;
    } else {
      final t = (i - 20.0) / math.max(1.0, wp - 20.0);
      final lifted = 168.0 + math.pow(t, 0.85).toDouble() * 87.0;
      table[i] = lifted.round().clamp(168, 255);
    }
  }

  cv.Mat? lutMat;
  try {
    lutMat = cv.Mat.fromList(1, 256, cv.MatType.CV_8UC1, table);
    return cv.LUT(smoothBase, lutMat);
  } finally {
    lutMat?.dispose();
  }
}

/// LUT da Camada 3 (Tracos de texto e linhas da tabela):
/// - Suprime ruido de papel abaixo de [noiseFloor];
/// - Aplica rampa suave anti-aliased de 18 niveis para bordas limpas sem serrilhado.
cv.Mat _applyStrokeBoostLut(
  cv.Mat strokesRaw, {
  required int noiseFloor,
  required double gain,
}) {
  final table = Uint8List(256);
  for (int i = 0; i < 256; i++) {
    if (i <= noiseFloor) {
      table[i] = 0;
    } else {
      final delta = (i - noiseFloor).toDouble();
      final ramp = delta < 18.0 ? (delta / 18.0) : 1.0;
      final effective = delta * (0.85 + (gain - 0.85) * ramp);
      table[i] = effective.round().clamp(0, 255);
    }
  }

  cv.Mat? lutMat;
  try {
    lutMat = cv.Mat.fromList(1, 256, cv.MatType.CV_8UC1, table);
    return cv.LUT(strokesRaw, lutMat);
  } finally {
    lutMat?.dispose();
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
