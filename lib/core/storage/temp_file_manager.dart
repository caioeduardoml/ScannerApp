import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Gerencia arquivos temporarios de captura e processamento no diretorio de cache,
/// garantindo limpeza segura para evitar crescimento indefinido de armazenamento.
class TempFileManager {
  static const String _sessionFolderName = 'scanner_session';

  Future<Directory> _getSessionDirectory() async {
    final cacheDir = await getTemporaryDirectory();
    final sessionDir = Directory(p.join(cacheDir.path, _sessionFolderName));
    if (!await sessionDir.exists()) {
      await sessionDir.create(recursive: true);
    }
    return sessionDir;
  }

  /// Gera um caminho unico para armazenar uma captura ou pagina processada.
  Future<String> createTempImagePath({
    required String prefix,
    String extension = 'jpg',
  }) async {
    final dir = await _getSessionDirectory();
    final timestamp = DateTime.now().microsecondsSinceEpoch;
    return p.join(dir.path, '${prefix}_$timestamp.$extension');
  }

  /// Remove um arquivo especifico com seguranca, ignorando se ja nao existir.
  Future<void> deleteFileIfExists(String? filePath) async {
    if (filePath == null || filePath.isEmpty) return;
    final file = File(filePath);
    if (await file.exists()) {
      await file.delete();
    }
  }

  /// Limpa todos os arquivos temporarios gerados na sessao atual.
  Future<void> clearSessionCache() async {
    final cacheDir = await getTemporaryDirectory();
    final sessionDir = Directory(p.join(cacheDir.path, _sessionFolderName));
    if (await sessionDir.exists()) {
      await sessionDir.delete(recursive: true);
    }
  }
}
