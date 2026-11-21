# Phase 3 Setup (`GEMINI_API_KEY` & Model)

## 1. Packages

Phase 3 uses the `http` package already added in Phase 2 (`pubspec.yaml`) to call the Gemini REST API—no additional packages are required.

## 2. Adding `GEMINI_API_KEY` to `.env.json`

Add your Gemini API key to `.env.json` alongside your existing `ORS_API_KEY` (already in `.gitignore`, so it will never be committed):

```json
{
  "ORS_API_KEY": "paste_your_ors_key_here",
  "GEMINI_API_KEY": "paste_your_gemini_key_here"
}
```

## 3. Selecting the Gemini Model

Phase 3 uses a **Flash** or **Flash-Lite** model (for example `gemini-2.5-flash` or `gemini-2.5-flash-lite`).  
Confirm which model name your API key supports before running `AssistantService` (configurable via `--dart-define=GEMINI_MODEL=...` if needed).

## 4. Running & Building

Run the app using `--dart-define-from-file=.env.json`:

```powershell
flutter run -d emulator-5554 --dart-define-from-file=.env.json
```

*(Or pass it inline: `flutter run -d emulator-5554 --dart-define=ORS_API_KEY=YOUR_ORS_API_KEY --dart-define=GEMINI_API_KEY=YOUR_GEMINI_API_KEY`)*

Build debug APK:

```powershell
flutter build apk --debug --dart-define-from-file=.env.json
```

## 5. Grounding & Offline Behavior

- `AssistantService` first searches local SQLite tables (`places`, `routes`, `stops`, `zones`, `fares`) for records matching the user's question.
- If no local records match, Gemini is **not** called and the assistant replies that there is no data for that trip.
- If `GEMINI_API_KEY` is omitted, offline, or rate-limited, the assistant surfaces a clear status/fallback message without inventing routes, fares, or times.
