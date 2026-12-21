import 'dart:js_interop';
import 'dart:typed_data';

@JS('Blob')
extension type _JSBlob._(JSObject _) implements JSObject {
  external factory _JSBlob(JSArray<JSAny> parts, _BlobPropertyBag options);
}

extension type _BlobPropertyBag._(JSObject _) implements JSObject {
  external factory _BlobPropertyBag({String type});
}

@JS('URL')
extension type _JSURL._(JSObject _) implements JSObject {
  external static String createObjectURL(_JSBlob blob);
  external static void revokeObjectURL(String url);
}

@JS('document.createElement')
external _JSAnchorElement _createElement(String tag);

extension type _JSAnchorElement._(JSObject _) implements JSObject {
  external set href(String value);
  external set download(String value);
  external void click();
}

Future<String> saveExportedFileImpl({
  required String filename,
  required Uint8List bytes,
  required String mimeType,
}) async {
  final blob = _JSBlob(
    <JSAny>[bytes.toJS].toJS,
    _BlobPropertyBag(type: mimeType),
  );
  final url = _JSURL.createObjectURL(blob);
  final anchor = _createElement('a')
    ..href = url
    ..download = filename;
  anchor.click();
  _JSURL.revokeObjectURL(url);
  return '已开始下载 $filename';
}
