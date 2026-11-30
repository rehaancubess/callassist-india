# Running this yourself

This repository is the CallAssist India source as published. A few things are
deliberately **not** in it, because they are either secrets or they identify
live infrastructure:

| What | Why it is missing | What to do |
|---|---|---|
| `android/app/google-services.json`<br>`ios/Runner/GoogleService-Info.plist` | Firebase project configuration | Create your own Firebase project and drop in its config files |
| SIP extension and password | A working login on a live trunk is a toll-fraud invitation — whoever finds it can place international calls on someone else's bill | Pass them at build time with `--dart-define=PBX_EXTENSION=... --dart-define=PBX_PASSWORD=...` |
| The PBX address | Points at a real Asterisk box | Pass `--dart-define=PBX_HOST=...`; the default is the placeholder `PBX_HOST` |
| `marketing/` | Film masters and assets, hundreds of megabytes, not code | — |

Everything else builds as-is.

```bash
flutter pub get
flutter run \
  --dart-define=PBX_HOST=your.pbx.host \
  --dart-define=PBX_EXTENSION=your-extension \
  --dart-define=PBX_PASSWORD=your-password
```

Without those defines the app still runs and shows every screen; it simply
cannot register with a PBX, and says so on screen.
