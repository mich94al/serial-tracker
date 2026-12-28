# Serial Tracker

Aplikacja **Flutter (Android & iOS)** do śledzenia obejrzanych odcinków seriali.

## Funkcje
- **Wyszukiwarka seriali** po polsku przez **TMDB API** (`language=pl-PL`) + tryb demo bez klucza.
- **Karta serialu** z wyborem sezonu, opisami, checkboxami „Obejrzane” oraz przyciskiem **„Oznacz cały sezon”**.
- **Moja lista** z paskiem postępu obejrzanych odcinków (zapis lokalny w `SharedPreferences`, struktura gotowa pod **Cloud Firestore**: `users/{uid}/watched/{seriesId}`).
- **CI/CD (GitHub Actions)**: automatyczny build `app-debug.apk` (Android) oraz `unsigned-ios.ipa` (iOS).

## Konfiguracja

### 1. Klucz TMDB API
1. Utwórz darmowe konto na [themoviedb.org](https://www.themoviedb.org/) i wygeneruj klucz API.
2. W repozytorium GitHub przejdź do **Settings → Secrets and variables → Actions** i dodaj sekret o nazwie `TMDB_API_KEY`.

### 2. Firebase (synchronizacja w chmurze)
Aby przełączyć zapis z lokalnego (`SharedPreferences`) na **Firebase Auth + Cloud Firestore**:
1. Utwórz projekt w [console.firebase.google.com](https://console.firebase.google.com).
2. Włącz **Authentication** i **Cloud Firestore**.
3. Uruchom lokalnie:
   ```bash
   flutter pub add firebase_core firebase_auth cloud_firestore
   flutterfire configure
   ```
4. Podmień implementację w `lib/services/watch_storage.dart` na zapis do `users/{uid}/watched/{seriesId}`.

## Pobieranie zbudowanej aplikacji
Wejdź w zakładkę **Actions** na GitHubie, wybierz najnowszy przebieg **Build Android & iOS** i pobierz artefakty:
- `android-debug-apk` (`app-debug.apk`)
- `ios-unsigned-ipa` (`unsigned-ios.ipa`)
