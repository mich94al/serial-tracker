import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static const String firestoreDatabaseId = 'serial-tracker-db';

  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      default:
        return web;
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyC9qpgAlgd44T-Xf_Ov-kZ9A4Og7fsQAzg',
    appId: '1:689757128589:web:d26a408ba92516dee89fc4',
    messagingSenderId: '689757128589',
    projectId: 'aerobic-mode-7tpdm',
    authDomain: 'aerobic-mode-7tpdm.firebaseapp.com',
    storageBucket: 'aerobic-mode-7tpdm.firebasestorage.app',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyAPO4hWiN4JsrMRNtZrrt-jyExdoNUDovM',
    appId: '1:689757128589:android:4ec6c6843ae6096be89fc4',
    messagingSenderId: '689757128589',
    projectId: 'aerobic-mode-7tpdm',
    storageBucket: 'aerobic-mode-7tpdm.firebasestorage.app',
  );
}
