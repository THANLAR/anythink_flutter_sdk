import 'dart:js_interop';

@JS('origin')
external JSString? get _globalOrigin;

bool sharesBrowserOrigin(Uri origin) {
  // Use the actual global origin. The location URL alone does not express the
  // inherited origin of an about:blank document or the origin of a blob URL.
  final context = Uri.tryParse(_globalOrigin?.toDart ?? '');
  return context != null &&
      context.scheme == origin.scheme &&
      context.host == origin.host &&
      context.port == origin.port;
}
