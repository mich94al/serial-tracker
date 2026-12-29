import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_sign_in/google_sign_in.dart';

class AuthService {
  static const String _webServerClientId =
      '689757128589-31jf0de9ihchcrge7gdl6ikjd6mvpjua.apps.googleusercontent.com';

  bool _googleInitialized = false;

  bool get isFirebaseReady => Firebase.apps.isNotEmpty;
  User? get currentUser =>
      isFirebaseReady ? FirebaseAuth.instance.currentUser : null;

  Future<void> _ensureGoogleInitialized() async {
    if (_googleInitialized) return;
    await GoogleSignIn.instance.initialize(
      serverClientId: _webServerClientId,
    );
    _googleInitialized = true;
  }

  /// Loguje użytkownika przez Google i zwraca obiekt [User] lub `null` jeśli anulowano.
  Future<User?> signInWithGoogle() async {
    if (!isFirebaseReady) {
      throw StateError('Firebase nie jest zainicjalizowany.');
    }

    if (kIsWeb) {
      try {
        final provider = GoogleAuthProvider();
        provider.setCustomParameters({'prompt': 'select_account'});
        final userCred =
            await FirebaseAuth.instance.signInWithPopup(provider);
        return userCred.user;
      } on FirebaseAuthException catch (e) {
        if (e.code == 'popup-closed-by-user' ||
            e.code == 'cancelled-popup-request') {
          return null;
        }
        rethrow;
      }
    }

    await _ensureGoogleInitialized();

    try {
      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw StateError('Nie udało się uzyskać tokenu ID od Google.');
      }
      final credential = GoogleAuthProvider.credential(idToken: idToken);
      final userCred =
          await FirebaseAuth.instance.signInWithCredential(credential);
      return userCred.user;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        return null;
      }
      rethrow;
    }
  }

  Future<void> signOut() async {
    if (!kIsWeb && _googleInitialized) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
    }
    if (isFirebaseReady) {
      await FirebaseAuth.instance.signOut();
    }
  }
}
