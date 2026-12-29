import 'pwa_install_service_stub.dart'
    if (dart.library.js_interop) 'pwa_install_service_web.dart' as impl;

enum PwaPlatform { ios, android, desktop }

enum PwaInstallOutcome { accepted, dismissed, unavailable }

/// Obsługuje wykrywanie platformy i natywny instalator PWA w przeglądarce.
class PwaInstallService {
  const PwaInstallService();

  bool get canPromptInstall => impl.canPromptInstall();
  bool get isStandalone => impl.isStandalone();
  PwaPlatform get platform => impl.detectPlatform();
  bool get isIosSafari => impl.isIosSafari();
  String get currentUrl => impl.currentUrl();

  Future<PwaInstallOutcome> promptInstall() => impl.promptInstall();
}
