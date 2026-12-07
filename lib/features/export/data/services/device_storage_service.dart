import 'dart:io';
import 'package:gal/gal.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:scanner_app/core/error/exceptions.dart';
import 'package:share_plus/share_plus.dart';

/// Gerencia salvamento local organizado, salvamento na galeria Android (MediaStore)
/// e compartilhamento via Intent nativo do sistema.
class DeviceStorageService {
  static const String _exportsFolderName = 'ScannerAppExports';

  /// Retorna o diretorio persistente onde PDFs e imagens exportados ficam organizados.
  Future<String> getExportsDirectoryPath() async {
    final baseDir = await getApplicationDocumentsDirectory();
    final exportsDir = Directory(p.join(baseDir.path, _exportsFolderName));
    if (!await exportsDir.exists()) {
      await exportsDir.create(recursive: true);
    }
    return exportsDir.path;
  }

  /// Salva imagens exportadas na galeria do dispositivo usando MediaStore (Android 10+ seguro).
  Future<void> saveImagesToGallery(List<String> imagePaths) async {
    if (imagePaths.isEmpty) return;

    try {
      final hasAccess = await Gal.hasAccess(toAlbum: true);
      if (!hasAccess) {
        final granted = await Gal.requestAccess(toAlbum: true);
        if (!granted) {
          throw const PermissionDeniedException(
            'Permissao para salvar na galeria foi negada.',
          );
        }
      }

      for (final path in imagePaths) {
        await Gal.putImage(path, album: 'ScannerApp');
      }
    } on PermissionDeniedException {
      rethrow;
    } catch (error) {
      throw ExportException(
        'Nao foi possivel salvar a imagem na galeria do dispositivo.',
        error,
      );
    }
  }

  /// Abre o menu nativo de compartilhamento do Android com os arquivos exportados.
  Future<void> shareFiles(
    List<String> filePaths, {
    required String mimeType,
    String? subject,
  }) async {
    if (filePaths.isEmpty) {
      throw const ExportException('Nenhum arquivo disponivel para compartilhar.');
    }

    try {
      final xFiles = filePaths
          .map((filePath) => XFile(filePath, mimeType: mimeType))
          .toList(growable: false);

      await Share.shareXFiles(
        xFiles,
        subject: subject ?? 'Documento escaneado',
      );
    } catch (error) {
      throw ExportException(
        'Nao foi possivel abrir o compartilhamento do sistema.',
        error,
      );
    }
  }
}
