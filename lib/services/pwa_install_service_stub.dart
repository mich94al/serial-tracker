import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'pwa_install_service.dart';

bool canPromptInstall() => false;

bool isStandalone() => false;

PwaPlatform detectPlatform() {
  switch (defaultTargetPlatform) {
    case TargetPlatform.iOS:
      return PwaPlatform.ios;
    case TargetPlatform.android:
      return PwaPlatform.android;
    default:
      return PwaPlatform.desktop;
  }
}

bool isIosSafari() => false;

String currentUrl() => 'https://serial-tracker.pages.dev';

Future<PwaInstallOutcome> promptInstall() async =>
    PwaInstallOutcome.unavailable;
