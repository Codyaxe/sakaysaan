# Phase 2 Setup (`pubspec.yaml` & API Key)

## 1. Packages to add to `pubspec.yaml`

Add these three packages under `dependencies:` in `pubspec.yaml`:

```yaml
dependencies:
  flutter:
    sdk: flutter
  cupertino_icons: ^1.0.8
  flutter_riverpod: ^3.5.0
  sqflite: ^2.4.6

  # Phase 2 packages
  flutter_map: ^7.0.2
  latlong2: ^0.9.1
  http: ^1.2.2
```

Or run this single command in your terminal (it updates `pubspec.yaml` automatically):

```powershell
flutter pub add flutter_map latlong2 http
```

## 2. Running with OpenRouteService (`ORS_API_KEY`)

Paste your key into `.env.json` (already listed in `.gitignore`, so it will never be committed):

```json
{
  "ORS_API_KEY": "paste_your_key_here"
}
```

Then run the app using `--dart-define-from-file=.env.json`:

```powershell
flutter run -d emulator-5554 --dart-define-from-file=.env.json
```

*(Or pass it inline: `flutter run -d emulator-5554 --dart-define=ORS_API_KEY=YOUR_ORS_API_KEY`)*

If `ORS_API_KEY` is omitted, offline, or rate-limited (HTTP 429), the app will fall back to the haversine `"straight-line estimate"`.
