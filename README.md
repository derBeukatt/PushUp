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
  vacation periods and app settings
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

## Health integration (Apple Health / Health Connect)

On iOS and Android, PushUp Tracker can optionally read heart rate recorded
during each workout and, separately, save completed workouts to the platform
health app. The feature is off by default, never prompts at app startup, and is
hidden on web/desktop and unsupported Android devices/profiles.

### Setup

Open **Settings → Health → Set up** (or **Manage** after setup) and follow the
five-step sheet:

1. Review what is read and stored, and open the in-app privacy policy if you
   want more detail. Choose **Not now** to leave the integration off.
2. Check platform readiness. On Android, install or update Health Connect from
   Google Play if needed. On iOS, Apple Health is ready on iOS 15+.
3. Grant permissions. PushUp Tracker asks only for heart-rate **read** access;
   workout **write** access is requested later only if you enable optional
   export.
4. Test the connection with a read over the last 48 hours. A no-data result is
   normal before a watch/strap has written heart rate; it explains both
   permission and sync possibilities.
5. Choose preferences: **Read heart rate for workouts** (on by default after
   setup), **Save workouts to Apple Health / Health Connect** (optional, off by
   default), **Sync past workouts** (30-day backfill), and **Clear imported
   heart rate data**.

Denied permissions, unavailable platforms, locked iPhones and missing
Health Connect installations each have recovery copy and an action to open the
relevant settings or store page.

### Heart-rate reading

- Reads only samples whose timestamps fall inside the completed workout's
  exact wall-clock window `[startedAt, endedAt]`. Out-of-window, implausible and
  duplicate samples are dropped before aggregation.
- Data is read on-device and stored only in the local database. Nothing is
  uploaded. Heart rate never changes rep counts, goals or streaks.
- Workouts completed while the integration is off are not fetched
  automatically; use **Sync past workouts** to backfill up to 30 days.
- Transient retries use a 1m / 5m / 15m / 1h / 6h / 24h backoff; no-data is
  retried at 1h / 6h / 24h and then stops. Permission-denied and unavailable
  results do not schedule timer retries; foreground resume/sync re-checks them
  once access or availability returns. Reads are foreground-only and
  serialized (one at a time).
- **Clear imported heart rate data** deletes local summaries and chart samples.
  It does not delete workouts or any data held by Apple Health or Health
  Connect.

### Optional workout export

- The export switch is separate from heart-rate reading, off by default, and
  requests workout/exercise write permission only when enabled. Export works
  even if heart-rate reading is turned off.
- Completing a workout saves locally first, then queues export without blocking
  navigation or the completion snackbar.
- Each completed workout is written as a strength-training session with its
  start and end time (activity: functional strength training on iOS, calisthenics
  on Health Connect; title "Push-up workout" on Android). No active-energy or
  heart-rate samples are fabricated.
- Exports are idempotent per saved session: the local `session_workout_exports`
  row tracks status and retries, and the platform write uses the session id
  (`clientRecordId` on Health Connect, `WorkoutMetadata.syncIdentifier` on
  HealthKit). A `written` row is never sent again; failed attempts retry on
  foreground triggers without creating duplicate records.
- Turning the integration or export off stops future writes but does not remove
  workouts already saved to Apple Health or Health Connect.

### Privacy and platform notes

- The in-app privacy policy is under **Settings → About → Privacy policy** and
  is linked from the setup sheet. Android's Health Connect rationale intent and
  `ViewPermissionUsageActivity` alias both open this screen via the `/privacy`
  route.
- Android uses Health Connect (not Google Fit), requires `compileSdk 37`,
  `FlutterFragmentActivity`, and declares `READ_HEART_RATE` and
  `WRITE_EXERCISE`. `READ_HEALTH_DATA_HISTORY` is intentionally not requested;
  backfill is limited to 30 days.
- iOS requires HealthKit capability/entitlements, `NSHealthShareUsageDescription`
  (heart-rate read) and `NSHealthUpdateUsageDescription` (optional workout
  export), and deployment target 15.0. HealthKit read authorization cannot be
  inferred from the permission sheet; the connection test and first successful
  read confirm it.
### iOS troubleshooting

PushUp Tracker only appears in the Health app or iOS Settings once a HealthKit
authorization request has completed. If the setup sheet reports that Apple
Health did not complete the permission request and the app is missing from
**Health → Sharing → Apps**:

1. Use a physical iPhone (Apple Health is not available in the Simulator).
2. Open `ios/Runner.xcworkspace` in Xcode → **Runner → Signing &
   Capabilities** and confirm **HealthKit** is enabled for the target and
   provisioning profile. In the Apple Developer portal, enable HealthKit for
   the App ID used to sign the build.
3. Check the installed build's signed entitlements:
   `codesign -d --entitlements :- <path-to-Runner.app>` must include
   `com.apple.developer.healthkit = true`.
4. Delete the app from the iPhone, rebuild/reinstall, and run health setup
   again. The system permission sheet should list Heart Rate read access, and
   PushUp Tracker should then appear in **Health → Sharing → Apps**.

- Physical-device verification on iOS and Android is still required before
  release. See [docs/health_on_device_checklist.md](docs/health_on_device_checklist.md),
  [docs/health_release_notes.md](docs/health_release_notes.md), and
  [docs/health_store_review_notes.md](docs/health_store_review_notes.md).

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
