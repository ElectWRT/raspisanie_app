import 'dart:js_interop';
import 'dart:typed_data';

@JS('raspisanieTelegram.ready')
external void _ready(JSFunction onBack);

@JS('raspisanieTelegram.setBackVisible')
external void _setBackVisible(JSBoolean visible);

@JS('raspisanieTelegram.downloadFile')
external void _download(JSUint8Array bytes, JSString name, JSString mimeType);

void telegramReady(void Function() onBack) => _ready(onBack.toJS);

void setTelegramBackVisible(bool visible) => _setBackVisible(visible.toJS);

void downloadInBrowser(Uint8List bytes, String name, String mimeType) =>
    _download(bytes.toJS, name.toJS, mimeType.toJS);
