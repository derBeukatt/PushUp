# PushUp Tracker

A Flutter app that automatically counts push-ups using the front camera and
on-device face detection, with daily/weekly/monthly goals, streak tracking and a
vacation/sickness mode that protects streaks.

The implementation follows [`Pushup_Tracker_App_v2.md`](Pushup_Tracker_App_v2.md).

## Current status

Milestones 1–6 are complete (MVP).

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

### Project layout

```text
lib/
  app/                # bootstrap, router, shell, theme
  data/db/            # Drift database, schema and provider
  domain/models/      # shared domain enums and models
  features/           # dashboard, workout, history, settings
```
