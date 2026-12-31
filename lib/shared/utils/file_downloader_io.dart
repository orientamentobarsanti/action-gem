import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

Future<String?> downloadTextFile({
  required String path,
  required String content,
}) async {
  final segments = path.split('/').where((s) => s.isNotEmpty).toList();
  final fileName = segments.isEmpty ? 'file.txt' : segments.last;

  final isMobile = Platform.isAndroid || Platform.isIOS;

  Directory baseDir;
  if (isMobile) {
    baseDir = await getTemporaryDirectory();
  } else {
    baseDir = (await _tryDownloadsDir()) ??
        await getApplicationDocumentsDirectory();
  }

  final targetDir = Directory('${baseDir.path}/action_gem_downloads');
  await targetDir.create(recursive: true);

  final file = File('${targetDir.path}/$fileName');
  await file.writeAsString(content, flush: true);

  if (isMobile) {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        text: fileName,
      ),
    );
    return 'Menu di condivisione aperto per $fileName';
  }

  return 'Salvato in ${file.path}';
}

Future<Directory?> _tryDownloadsDir() async {
  try {
    return await getDownloadsDirectory();
  } catch (_) {
    return null;
  }
}