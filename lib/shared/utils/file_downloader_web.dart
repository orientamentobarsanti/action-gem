import 'dart:convert';
import 'dart:js_interop';
import 'package:web/web.dart' as web;

Future<String?> downloadTextFile({
  required String path,
  required String content,
}) async {
  final segments = path.split('/').where((s) => s.isNotEmpty).toList();
  final fileName = segments.isEmpty ? 'file.txt' : segments.last;

  final bytes = utf8.encode(content);
  final parts = <JSAny>[bytes.toJS].toJS;
  final blob =
      web.Blob(parts, web.BlobPropertyBag(type: 'text/plain;charset=utf-8'));
  final url = web.URL.createObjectURL(blob);

  final anchor = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = url
    ..download = fileName
    ..style.display = 'none';

  web.document.body?.appendChild(anchor);
  anchor.click();
  anchor.remove();
  web.URL.revokeObjectURL(url);

  return 'Download avviato: $fileName';
}