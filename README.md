# PushUp Tracker

A Flutter app that automatically counts push-ups using the front camera and
on-device face detection, or by listening to rep numbers you say out loud. It
includes daily/weekly/monthly goals, streak tracking and a vacation/sickness
mode that protects streaks.

The implementation follows [`Pushup_Tracker_App_v2.md`](Pushup_Tracker_App_v2.md).
Voice rep counting follows [`Voice_Rep_Counting_Plan.md`](Voice_Rep_Counting_Plan.md).

## Current status

Milestones 1–6 of the MVP are complete, and voice rep counting is implemented.

**Milestone 1 — project setup & foundations**

- Feature-first Flutter project structure
- Material 3 theme with light/dark/system appearance modes
- `go_router` navigation with a persistent bottom-navigation shell
- Riverpod state-management foundation
- Drift/SQLite schema for sessions, daily totals, goals, streak state,
  vacation periods and app settings, with an explicit migration strategy
- Dashboard, history, workout and settings screen shells

**Milestone 2 — domain logic**

- Date-only calendar model with ISO week and month boundaries
- Goal aggregation for daily, weekly and monthly targets
- Vacation/sickness periods with inclusive ranges, open-ended mode,
  normalization, and overlap validation
- Deterministic streak calculator that skips exempt days, handles pending
  days, and tracks current/longest streaks
- Unit coverage for date boundaries, aggregation, vacation rules and streaks

**Milestone 3 — camera & rep counting MVP**

- `camera` plugin service abstraction (front camera, frame stream, switch,
  pause/resume) with a fake for tests
- `google_mlkit_face_detection` service abstraction (on-device only)
- Pure, fully unit-testable `RepDetector` state machine:
  calibration, up/down phases, hysteresis thresholds, sensitivity presets,
  debounce, min down-duration, amplitude guard, no-face pause, manual pause,
  rep-just-counted signal
- Pure, clock-injected `RestTimer` (default 60s, +/-15s, 15s minimum, cancel,
  expiry)
- Riverpod providers wiring camera, face detector, rep detector and rest timer
- Workout screen: camera preview, rep counter, session timer, phase indicator,
  calibration/detection hints, rest timer panel (+15s/-15s/cancel), start /
  pause / resume / finish, manual +/- rep correction
- Unit coverage for the rep detector and rest timer

**Milestone 4 — persistence & dashboard**

- `WorkoutRepository` (Drift-backed) with seeded default goals/streak state
- Save completed workout sessions (transactional) with duration + rep count
- Recompute and persist daily totals (`daily_totals`) and streak state after saves
- Dashboard wired to real DB data via Riverpod streams (today/week/month totals,
  goal progress bars, current streak, recent sessions, vacation banner)
- Workout finish now saves the session and returns to dashboard with feedback
- Repository tests covering seeding, saving, totals, and streak recomputation

**Milestone 5 — history & analytics**

- `fl_chart` bar chart showing last 7 days of daily totals (today highlighted)
- History screen wired to real session/totals streams (recent sessions list)
- Clear empty state when no workouts exist
- Widget tests for history empty state and session list rendering

**Milestone 6 — polish & hardening**

- Settings CRUD for daily/weekly/monthly goals and vacation/sickness periods
  (inclusive ranges, open-ended mode, same-mode merge, conflict rejection)
- Persisted preferences in `app_settings`: theme mode, detection sensitivity,
  rest-timer duration and haptics — restored on startup via
  `settingsBootstrapProvider`
- Rest timer now pauses rep detection while running; haptic alert on expiry
- Permission/camera initialization errors surfaced in the workout UI with retry
- App lifecycle handling: detection auto-pauses when backgrounded and resumes
  on foreground (unless a rest timer is active)
- Icon-button tooltips / accessibility labels in the workout screen
- Repository tests for settings persistence and vacation CRUD; settings screen
  widget test

All acceptance criteria for the MVP are implemented. Device-camera/manual
verification on a physical device is recommended before release.

## Voice rep counting

Choose **Voice** in Settings → Rep counting mode. Voice mode uses only the
microphone: no camera, face detection, or motion sensors are started.

- Say the absolute number of completed reps ("twenty three"). The count moves
  forward monotonically, so cumulative partial results do not double-count and
  a skipped number self-heals with the next number spoken.
- Fast counting stays accurate: if the recognizer concatenates consecutive rep
  numbers into one token (`"2"` then `"3"` becomes `23`), the count advances to
  the last spoken rep (`3`). Implausible jumps are ignored instead of locking
  the counter far ahead of the real count.
- Number words are supported in English, German, Spanish, French, Italian,
  Portuguese and Dutch. Other languages still work when the recognizer returns
  digits.
- `+1` / `-1` remain available for corrections, and they stay in sync with the
  spoken counter.
- The microphone pauses during rest, when the session is paused, and when the
  app goes to the background. It restarts automatically on resume.
- If permission is denied or speech recognition is unavailable, the workout
  still starts and `+1` keeps working.
- Voice mode skips the camera countdown and starts directly from the dashboard.

### Privacy

- Audio is never recorded or stored by the app.
- Transcripts live only in memory and are cleared after a few seconds and when
  the session ends.
- On-device recognition is preferred when the language is downloaded. Otherwise
  the system speech service may use the network.
- Camera detection remains fully on-device.

### Platform notes

- Android uses the system speech recognizer; the device may beep when listening
  starts and stops.
- iOS recognition sessions are restarted automatically after the platform's
  one-minute limit.
- The iOS simulator often needs speech voices downloaded before recognition
  works; test voice counting on a physical device.
- If a language pack is missing, the app falls back to the device default
  recognizer and the digits-only parser.

## Voice recognition tuning

The speech recognizer is tuned for fast, normal-volume counting:

- Partial results update the rep count while a number is being spoken.
- The recognizer waits up to 2 seconds for a result before treating the input
  as silence. This leaves enough time for a single spoken digit such as "one"
  to be recognized on the first utterance.
- A finished utterance hands off to the next listen session in about 120 ms so
  reps can be counted continuously without long gaps.
- Concatenated fast numbers such as `23` or `1920` are unpacked against the
  current count, so counting quickly does not skip ahead.
- Recognition stays open for up to 45 seconds to avoid repeated listener churn.
- A 0.20 confidence threshold accepts normal-volume results while clearly weak
  hypotheses remain visible but do not change the count.

If you still have trouble recognizing numbers, try speaking slightly louder
or closer to the microphone; you can also adjust the device’s microphone
gain in system settings.

## Getting started

```bash
flutter pub get
dart run build_runner build
flutter run
```

### Quality checks

```bash
flutter analyze
flutter test
```

### Voice device checklist

Before releasing voice counting, verify on physical devices:

- Grant and deny microphone permission; revoke it mid-session.
- Count 1–50 in each supported language.
- Skip a number and confirm the next spoken number corrects the count.
- Count quickly and confirm partial results do not double-count.
- Background/foreground the app, lock the screen, and take an incoming call.
- Try airplane mode with and without an offline language pack.
- Start, cancel and let the rest timer expire.
- Finish a workout and confirm the saved rep count.
- Confirm no camera or motion-sensor activity in voice mode.
- Confirm no audio file or transcript is written to storage.

### Project layout

```text
lib/
  app/                # bootstrap, router, shell, theme
  data/db/            # Drift database, schema and provider
  domain/models/      # shared domain enums and models
  features/           # dashboard, workout, history, settings
```
