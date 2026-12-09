import 'dart:typed_data';

void telegramReady(void Function() onBack) {}

void setTelegramBackVisible(bool visible) {}

void downloadInBrowser(Uint8List bytes, String name, String mimeType) {
  throw UnsupportedError('Browser downloads require a web build.');
}
