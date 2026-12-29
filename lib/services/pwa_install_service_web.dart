import 'dart:js_interop';
import 'pwa_install_service.dart';

@JS('window.__pwaBridge')
external _PwaBridgeJs? get _pwaBridge;

extension type _PwaBridgeJs._(JSObject _) implements JSObject {
  external bool canInstall();
  external bool isStandalone();
  external String platform();
  external bool isIosSafari();
  external String currentUrl();
  external JSPromise<JSString> promptInstall();
}

bool canPromptInstall() => _pwaBridge?.canInstall() ?? false;

bool isStandalone() => _pwaBridge?.isStandalone() ?? false;

PwaPlatform detectPlatform() {
  switch (_pwaBridge?.platform()) {
    case 'ios':
      return PwaPlatform.ios;
    case 'android':
      return PwaPlatform.android;
    default:
      return PwaPlatform.desktop;
  }
}

bool isIosSafari() => _pwaBridge?.isIosSafari() ?? false;

String currentUrl() =>
    _pwaBridge?.currentUrl() ?? 'https://serial-tracker.pages.dev';

Future<PwaInstallOutcome> promptInstall() async {
  final bridge = _pwaBridge;
  if (bridge == null) return PwaInstallOutcome.unavailable;
  try {
    final result = (await bridge.promptInstall().toDart).toDart;
    switch (result) {
      case 'accepted':
        return PwaInstallOutcome.accepted;
      case 'dismissed':
        return PwaInstallOutcome.dismissed;
      default:
        return PwaInstallOutcome.unavailable;
    }
  } catch (_) {
    return PwaInstallOutcome.unavailable;
  }
}
