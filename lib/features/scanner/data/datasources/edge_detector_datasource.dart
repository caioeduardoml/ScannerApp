import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;
import 'package:google_mlkit_object_detection/google_mlkit_object_detection.dart';
import 'package:opencv_dart/opencv_dart.dart' as cv;
import 'package:scanner_app/core/error/exceptions.dart';
import 'package:scanner_app/features/scanner/domain/entities/document_point.dart';
import 'package:scanner_app/features/scanner/domain/entities/document_quad.dart';

/// Retangulo normalizado [0.0, 1.0] usado para transferir a ROI do ML Kit ao Isolate.
final class _NormalizedRect {
  const _NormalizedRect({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  final double left;
  final double top;
  final double right;
  final double bottom;

  double get width => (right - left).clamp(0.0, 1.0);
  double get height => (bottom - top).clamp(0.0, 1.0);
  double get area => width * height;
}

/// DataSource hibrido de deteccao de bordas:
/// - Google ML Kit (ObjectDetector) identifica a regiao principal do documento;
/// - OpenCV em Isolate.run extrai com precisao os 4 vertices reais via Canny + Contornos.
class EdgeDetectorDataSource {
  EdgeDetectorDataSource()
      : _singleImageDetector = ObjectDetector(
          options: ObjectDetectorOptions(
            mode: DetectionMode.single,
            classifyObjects: false,
            multipleObjects: false,
          ),
        );

  final ObjectDetector _singleImageDetector;

  /// Executa a deteccao de alta precisao sobre a imagem recem-capturada em disco.
  Future<DocumentQuad> detectFromFile(String imagePath) async {
    try {
      // 1. Consulta o ML Kit para obter a bounding box guia do documento (se disponivel).
      final inputImage = InputImage.fromFilePath(imagePath);
      final detectedObjects = await _singleImageDetector.processImage(inputImage);

      Rect? mlKitBoundingBox;
      if (detectedObjects.isNotEmpty) {
        detectedObjects.sort(
          (a, b) => (b.boundingBox.width * b.boundingBox.height)
              .compareTo(a.boundingBox.width * a.boundingBox.height),
        );
        mlKitBoundingBox = detectedObjects.first.boundingBox;
      }

      // 2. Executa o refinamento de 4 vertices com OpenCV fora da UI thread.
      final rawBox = mlKitBoundingBox == null
          ? null
          : (
              left: mlKitBoundingBox.left,
              top: mlKitBoundingBox.top,
              right: mlKitBoundingBox.right,
              bottom: mlKitBoundingBox.bottom,
            );

      final quad = await Isolate.run(
        () => _detectQuadFromFileIsolate(
          imagePath: imagePath,
          mlKitRawBox: rawBox,
        ),
      );

      return quad;
    } catch (error) {
      throw EdgeDetectionException(
        'Falha ao detectar bordas do documento capturado.',
        error,
      );
    }
  }

  /// Executa deteccao rapida no plano Y (luminancia) de um frame da camera em Isolate.
  Future<DocumentQuad?> detectFromLumaFrame({
    required Uint8List lumaBytes,
    required int width,
    required int height,
    required int bytesPerRow,
    required int sensorOrientation,
  }) async {
    try {
      return await Isolate.run(
        () => _detectQuadFromLumaIsolate(
          lumaBytes: lumaBytes,
          width: width,
          height: height,
          bytesPerRow: bytesPerRow,
          sensorOrientation: sensorOrientation,
        ),
      );
    } catch (_) {
      // Em tempo real, descartar um frame com erro e preferivel a interromper o preview.
      return null;
    }
  }

  Future<void> dispose() async {
    await _singleImageDetector.close();
  }
}

/// Funcao top-level executada em Isolate para detectar os 4 vertices a partir de arquivo.
DocumentQuad _detectQuadFromFileIsolate({
  required String imagePath,
  required ({double left, double top, double right, double bottom})? mlKitRawBox,
}) {
  cv.Mat? src;
  cv.Mat? resized;
  cv.Mat? gray;

  try {
    src = cv.imread(imagePath, flags: cv.IMREAD_COLOR);
    if (src.isEmpty) {
      return DocumentQuad.defaultFallback;
    }

    final origW = src.cols.toDouble();
    final origH = src.rows.toDouble();

    _NormalizedRect? roiHint;
    if (mlKitRawBox != null && origW > 0 && origH > 0) {
      roiHint = _NormalizedRect(
        left: (mlKitRawBox.left / origW).clamp(0.0, 1.0),
        top: (mlKitRawBox.top / origH).clamp(0.0, 1.0),
        right: (mlKitRawBox.right / origW).clamp(0.0, 1.0),
        bottom: (mlKitRawBox.bottom / origH).clamp(0.0, 1.0),
      );
    }

    // Downscale para no maximo 720px no maior lado: rapido e baixo uso de RAM.
    const maxDim = 720.0;
    final scale = math.min(1.0, maxDim / math.max(origW, origH));
    final targetW = math.max(1, (origW * scale).round());
    final targetH = math.max(1, (origH * scale).round());

    resized = scale < 1.0
        ? cv.resize(src, (targetW, targetH), interpolation: cv.INTER_AREA)
        : src.clone();

    // 1. Tenta primeiro segmentacao por cor/saturacao (LAB + HSV) para separar a folha branca
    // de mesas bege/claras sem cair em tabelas ou diagramas internos.
    final colorDetected = _extractBestQuadFromColorLabHsv(
      resized,
      roiHint: roiHint,
    );
    if (colorDetected != null && colorDetected.isValidForCrop) {
      // Margem de seguranca de 1.5% evita cortar linhas ou rodapes proximos a borda da folha.
      return colorDetected.expandByMargin(0.015);
    }

    // 2. Fallback via Canny em escala de cinza (util quando fundo e folha tem mesma cor).
    gray = cv.cvtColor(resized, cv.COLOR_BGR2GRAY);

    final detected = _extractBestQuadFromGray(gray, roiHint: roiHint);
    if (detected != null && detected.isValidForCrop) {
      return detected.expandByMargin(0.015);
    }

    // Fallback inteligente: usa a bounding box do ML Kit se ela tiver area razoavel.
    if (roiHint != null && roiHint.area >= 0.12) {
      return DocumentQuad(
        topLeft: DocumentPoint(x: roiHint.left, y: roiHint.top),
        topRight: DocumentPoint(x: roiHint.right, y: roiHint.top),
        bottomRight: DocumentPoint(x: roiHint.right, y: roiHint.bottom),
        bottomLeft: DocumentPoint(x: roiHint.left, y: roiHint.bottom),
        confidence: 0.55,
      );
    }

    return DocumentQuad.defaultFallback;
  } finally {
    gray?.dispose();
    resized?.dispose();
    src?.dispose();
  }
}

/// Funcao top-level executada em Isolate para detectar bordas no stream da camera.
DocumentQuad? _detectQuadFromLumaIsolate({
  required Uint8List lumaBytes,
  required int width,
  required int height,
  required int bytesPerRow,
  required int sensorOrientation,
}) {
  cv.Mat? rawGray;
  cv.Mat? oriented;
  cv.Mat? resized;

  try {
    // Compacta o buffer caso bytesPerRow possua padding lateral no sensor Android.
    final packed = _stripRowPadding(
      bytes: lumaBytes,
      width: width,
      height: height,
      bytesPerRow: bytesPerRow,
    );

    rawGray = cv.Mat.fromList(height, width, cv.MatType.CV_8UC1, packed);

    // Alinha a imagem ao modo retrato conforme a orientacao do sensor da camera.
    oriented = switch (sensorOrientation) {
      90 => cv.rotate(rawGray, cv.ROTATE_90_CLOCKWISE),
      180 => cv.rotate(rawGray, cv.ROTATE_180),
      270 => cv.rotate(rawGray, cv.ROTATE_90_COUNTERCLOCKWISE),
      _ => rawGray.clone(),
    };

    const maxDim = 480.0;
    final scale = math.min(
      1.0,
      maxDim / math.max(oriented.cols.toDouble(), oriented.rows.toDouble()),
    );
    final targetW = math.max(1, (oriented.cols * scale).round());
    final targetH = math.max(1, (oriented.rows * scale).round());

    resized = scale < 1.0
        ? cv.resize(oriented, (targetW, targetH), interpolation: cv.INTER_AREA)
        : oriented.clone();

    final quad = _extractBestQuadFromGray(resized);
    if (quad != null && quad.isValidForCrop) {
      return quad;
    }
    return null;
  } finally {
    resized?.dispose();
    oriented?.dispose();
    rawGray?.dispose();
  }
}

/// Segmenta a folha de papel usando diferenca de cor/saturacao (HSV + LAB):
/// folhas brancas possuem alta luminancia (L) e baixa saturacao (S), enquanto mesas bege/madeira
/// possuem maior saturacao. O fechamento morfologico amplo preenche tabelas e circuitos internos
/// para que o contorno externo corresponda a folha inteira.
DocumentQuad? _extractBestQuadFromColorLabHsv(
  cv.Mat bgr, {
  _NormalizedRect? roiHint,
}) {
  cv.Mat? blurred;
  cv.Mat? hsv;
  cv.VecMat? hsvChannels;
  cv.Mat? lab;
  cv.VecMat? labChannels;
  cv.Mat? invSat;
  cv.Mat? paperScore;
  cv.Mat? mask;
  cv.Mat? closeKernel;
  cv.Mat? closed;
  cv.Mat? openKernel;
  cv.Mat? cleaned;
  cv.VecVecPoint? contours;
  cv.VecVec4i? hierarchy;

  try {
    final imgW = bgr.cols.toDouble();
    final imgH = bgr.rows.toDouble();
    final totalArea = imgW * imgH;
    if (totalArea <= 0) return null;

    blurred = cv.gaussianBlur(bgr, (5, 5), 0);

    hsv = cv.cvtColor(blurred, cv.COLOR_BGR2HSV);
    hsvChannels = cv.split(hsv);

    lab = cv.cvtColor(blurred, cv.COLOR_BGR2Lab);
    labChannels = cv.split(lab);

    // Folha branca = baixa saturacao (invSat alto) + alta luminancia (labChannels[0] alto).
    invSat = cv.bitwiseNOT(hsvChannels[1]);
    paperScore = cv.addWeighted(invSat, 0.55, labChannels[0], 0.45, 0.0);

    final (_, otsuMask) = cv.threshold(
      paperScore,
      0,
      255,
      cv.THRESH_BINARY | cv.THRESH_OTSU,
    );
    mask = otsuMask;

    // Fechamento morfologico amplo preenche tabelas, linhas e diagramas dentro da folha.
    closeKernel = cv.getStructuringElement(cv.MORPH_RECT, (25, 25));
    closed = cv.morphologyEx(mask, cv.MORPH_CLOSE, closeKernel);

    // Abertura morfologica remove pequenos reflexos ou objetos claros isolados na mesa.
    openKernel = cv.getStructuringElement(cv.MORPH_RECT, (9, 9));
    cleaned = cv.morphologyEx(closed, cv.MORPH_OPEN, openKernel);

    final result = cv.findContours(
      cleaned,
      cv.RETR_EXTERNAL,
      cv.CHAIN_APPROX_SIMPLE,
    );
    contours = result.$1;
    hierarchy = result.$2;

    DocumentQuad? bestQuad;
    double bestScore = 0.0;

    for (int i = 0; i < contours.length; i++) {
      final contour = contours[i];
      final area = cv.contourArea(contour);
      final areaRatio = area / totalArea;

      if (areaRatio < 0.14 || areaRatio > 0.96) continue;

      final perimeter = cv.arcLength(contour, true);
      cv.VecPoint? quadApprox;

      // Tenta aproximacao poligonal progressiva para obter os 4 cantos reais da folha.
      for (final epsFactor in const [0.02, 0.03, 0.04, 0.05]) {
        final approx = cv.approxPolyDP(contour, epsFactor * perimeter, true);
        if (approx.length == 4 && cv.isContourConvex(approx)) {
          quadApprox = approx;
          break;
        }
        approx.dispose();
      }

      if (quadApprox == null) continue;

      try {
        final points = <DocumentPoint>[];
        for (int p = 0; p < 4; p++) {
          final pt = quadApprox[p];
          points.add(
            DocumentPoint.fromPixels(
              px: pt.x.toDouble(),
              py: pt.y.toDouble(),
              imageWidth: imgW,
              imageHeight: imgH,
            ),
          );
        }

        final candidate = DocumentQuad.fromUnorderedPoints(
          points,
          confidence: (0.72 + (areaRatio * 0.26)).clamp(0.72, 0.98),
        );

        if (!candidate.isValidForCrop) continue;

        var score = areaRatio;
        if (roiHint != null) {
          score += _computeCenterAlignmentBonus(candidate, roiHint) * 0.35;
        }

        if (score > bestScore) {
          bestScore = score;
          bestQuad = candidate;
        }
      } finally {
        quadApprox.dispose();
      }
    }

    return bestQuad;
  } finally {
    hierarchy?.dispose();
    contours?.dispose();
    cleaned?.dispose();
    openKernel?.dispose();
    closed?.dispose();
    closeKernel?.dispose();
    mask?.dispose();
    paperScore?.dispose();
    invSat?.dispose();
    labChannels?.dispose();
    lab?.dispose();
    hsvChannels?.dispose();
    hsv?.dispose();
    blurred?.dispose();
  }
}

/// Nucleo OpenCV compartilhado: suavizacao, Canny, fechamento morfologico e aproximacao poligonal.
DocumentQuad? _extractBestQuadFromGray(
  cv.Mat gray, {
  _NormalizedRect? roiHint,
}) {
  cv.Mat? blurred;
  cv.Mat? edges;
  cv.Mat? kernel;
  cv.Mat? closed;
  cv.VecVecPoint? contours;
  cv.VecVec4i? hierarchy;

  try {
    final imgW = gray.cols.toDouble();
    final imgH = gray.rows.toDouble();
    final totalArea = imgW * imgH;
    if (totalArea <= 0) return null;

    blurred = cv.gaussianBlur(gray, (5, 5), 0);

    // Limiarizacao Canny balanceada para folhas claras sobre mesas de varios tons.
    edges = cv.canny(blurred, 50, 150);

    // Fechamento morfologico reconecta pequenas falhas na borda do documento.
    kernel = cv.getStructuringElement(cv.MORPH_RECT, (5, 5));
    closed = cv.morphologyEx(edges, cv.MORPH_CLOSE, kernel);

    final result = cv.findContours(
      closed,
      cv.RETR_EXTERNAL,
      cv.CHAIN_APPROX_SIMPLE,
    );
    contours = result.$1;
    hierarchy = result.$2;

    DocumentQuad? bestQuad;
    double bestScore = 0.0;

    for (int i = 0; i < contours.length; i++) {
      final contour = contours[i];
      final area = cv.contourArea(contour);
      final areaRatio = area / totalArea;

      // Descarta ruidos muito pequenos (< 10%) ou a borda inteira da foto (> 96%).
      if (areaRatio < 0.10 || areaRatio > 0.96) continue;

      final perimeter = cv.arcLength(contour, true);
      final approx = cv.approxPolyDP(contour, 0.02 * perimeter, true);

      try {
        if (approx.length != 4) continue;
        if (!cv.isContourConvex(approx)) continue;

        final points = <DocumentPoint>[];
        for (int p = 0; p < 4; p++) {
          final pt = approx[p];
          points.add(
            DocumentPoint.fromPixels(
              px: pt.x.toDouble(),
              py: pt.y.toDouble(),
              imageWidth: imgW,
              imageHeight: imgH,
            ),
          );
        }

        final candidate = DocumentQuad.fromUnorderedPoints(
          points,
          confidence: (0.65 + (areaRatio * 0.35)).clamp(0.65, 0.98),
        );

        // Pontua o candidato priorizando area util e alinhamento com a ROI do ML Kit.
        var score = areaRatio;
        if (roiHint != null) {
          final overlapBonus = _computeCenterAlignmentBonus(candidate, roiHint);
          score += overlapBonus * 0.35;
        }

        if (score > bestScore) {
          bestScore = score;
          bestQuad = candidate;
        }
      } finally {
        approx.dispose();
      }
    }

    return bestQuad;
  } finally {
    hierarchy?.dispose();
    contours?.dispose();
    closed?.dispose();
    kernel?.dispose();
    edges?.dispose();
    blurred?.dispose();
  }
}

/// Remove bytes de padding horizontal de planos YUV quando bytesPerRow > width.
Uint8List _stripRowPadding({
  required Uint8List bytes,
  required int width,
  required int height,
  required int bytesPerRow,
}) {
  if (bytesPerRow == width && bytes.length >= width * height) {
    return bytes.sublist(0, width * height);
  }
  final output = Uint8List(width * height);
  for (int row = 0; row < height; row++) {
    final srcOffset = row * bytesPerRow;
    final dstOffset = row * width;
    if (srcOffset + width <= bytes.length) {
      output.setRange(dstOffset, dstOffset + width, bytes, srcOffset);
    }
  }
  return output;
}

double _computeCenterAlignmentBonus(DocumentQuad quad, _NormalizedRect roi) {
  final quadCx =
      (quad.topLeft.x + quad.topRight.x + quad.bottomRight.x + quad.bottomLeft.x) / 4.0;
  final quadCy =
      (quad.topLeft.y + quad.topRight.y + quad.bottomRight.y + quad.bottomLeft.y) / 4.0;
  final roiCx = (roi.left + roi.right) / 2.0;
  final roiCy = (roi.top + roi.bottom) / 2.0;

  final dist = math.sqrt(
    math.pow(quadCx - roiCx, 2) + math.pow(quadCy - roiCy, 2),
  );
  return (1.0 - dist * 2.0).clamp(0.0, 1.0);
}
