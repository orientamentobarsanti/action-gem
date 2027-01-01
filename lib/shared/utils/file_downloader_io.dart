import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

const MethodChannel _androidDownloadChannel =
    MethodChannel('com.orientabarsanti.action_gem/file_downloader');

Future<String?> downloadTextFile({
  required String path,
  required String content,
}) async {
  final segments = path.split('/').where((s) => s.isNotEmpty).toList();
  final fileName = segments.isEmpty ? 'file.txt' : segments.last;

  if (Platform.isAndroid) {
    final savedLocation = await _androidDownloadChannel.invokeMethod<String>(
      'saveToDownloads',
      <String, dynamic>{
        'fileName': fileName,
        'content': content,
        'mimeType': _mimeTypeFor(fileName),
      },
    );
    if (savedLocation == null || savedLocation.isEmpty) {
      throw PlatformException(
        code: 'DOWNLOAD_EMPTY_RESULT',
        message: 'Salvataggio in Download non confermato dal sistema.',
      );
    }
    return 'Salvato in $savedLocation';
  }

  if (Platform.isIOS) {
    final baseDir = await getTemporaryDirectory();
    final targetDir = Directory('${baseDir.path}/action_gem_downloads');
    await targetDir.create(recursive: true);
    final file = File('${targetDir.path}/$fileName');
    await file.writeAsString(content, flush: true);

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        text: fileName,
      ),
    );
    return 'Menu di condivisione aperto per $fileName';
  }

  final baseDir = (await _tryDownloadsDir()) ??
      await getApplicationDocumentsDirectory();
  final targetDir = Directory('${baseDir.path}/action_gem_downloads');
  await targetDir.create(recursive: true);

  final file = File('${targetDir.path}/$fileName');
  await file.writeAsString(content, flush: true);

  return 'Salvato in ${file.path}';
}

String _mimeTypeFor(String fileName) {
  final lower = fileName.toLowerCase();
  if (lower.endsWith('.json')) return 'application/json';
  if (lower.endsWith('.yaml') || lower.endsWith('.yml')) {
    return 'application/x-yaml';
  }
  if (lower.endsWith('.md')) return 'text/markdown';
  if (lower.endsWith('.html') || lower.endsWith('.htm')) return 'text/html';
  if (lower.endsWith('.css')) return 'text/css';
  if (lower.endsWith('.js')) return 'application/javascript';
  return 'text/plain';
}

Future<Directory?> _tryDownloadsDir() async {
  try {
    return await getDownloadsDirectory();
  } catch (_) {
    return null;
  }
}
