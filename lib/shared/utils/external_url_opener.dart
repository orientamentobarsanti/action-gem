import 'external_url_opener_stub.dart'
    if (dart.library.js_interop) 'external_url_opener_web.dart'
    if (dart.library.io) 'external_url_opener_io.dart' as impl;

Future<bool> openExternalUrl(String url) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
    return Future<bool>.value(false);
  }
  return impl.openExternalUrl(uri.toString());
}
