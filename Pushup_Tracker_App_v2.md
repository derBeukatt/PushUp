# Push-Up Tracker (Flutter) — Implementation Plan

## 1. Overview
Build a Flutter mobile app that **automatically counts push-ups using the front camera and on-device face detection (facial recognition)** (a rep is counted when the user’s face moves closer to the camera during the down phase and farther away during the up phase, completing a valid push-up cycle). The app helps users stay consistent with **daily/weekly/monthly goals**, tracks progress over time, and includes a **vacation/sickness mode** that protects streaks when routines are intentionally paused.

The plan targets a modern, maintainable Flutter setup with clear state management, local persistence, and testable business logic.

---

## 2. Core Requirements

### A. Automatic Push-Up Counting (Camera + Face Detection)
* Use the device **front camera** to detect the user’s face in real time (on-device only; no video uploaded).
* Count a push-up repetition based on face distance changes:
  * **Down phase**: face bounding box grows / estimated distance decreases beyond a calibrated threshold.
  * **Up phase**: face returns near the starting position.
  * A rep is counted only when a full **down → up** cycle is completed with debounce/timing guards.
* Provide a **calibration/setup step** before a session:
  * User positions phone on the floor facing up (or angled) so face is visible in plank/top position.
  * App captures baseline face size/distance and sets dynamic thresholds.
* Show live session feedback:
  * Current rep count, session timer, current phase (Up/Down), and detection confidence/status.
  * Clear guidance when no face is detected (“Move face into frame”, “Improve lighting”).
* Include manual controls:
  * **Start / Pause / Resume / Finish** session.
  * **Manual +1 / -1** correction (for miscounts) before saving.
* **In-workout pause timer (rest timer):**
  * User can trigger a pause timer during an active workout (e.g., between sets/rest).
  * Default duration is **1:00 minute**.
  * User can adjust duration with **+15s / -15s** buttons (minimum 15 seconds; sensible max such as 10 minutes).
  * Timer displays a visible countdown; when it reaches zero, play a subtle alert/haptic (if enabled) and return to ready/active workout state.
  * User can **cancel** the pause timer early.
  * While the pause timer is running, push-up detection is paused (no reps counted) and the session is clearly marked as "Resting/Paused timer".
* Save only **completed/confirmed sessions** to history (discard accidental empty sessions unless user explicitly saves).

### B. Goals (Daily / Weekly / Monthly)
* Allow users to set goals for:
  * **Daily** push-ups (e.g., 50/day)
  * **Weekly** push-ups (e.g., 300/week)
  * **Monthly** push-ups (e.g., 1200/month)
* Display progress toward each goal with progress bars/rings and numeric totals (e.g., `32 / 50 today`).
* Support goal updates without losing historical data.
* Define goal-counting rules clearly:
  * Reps count toward the day/week/month of the session’s local completion time.
  * Sessions spanning midnight count toward the day they end (MVP rule; document in code).

### C. Progress Tracking & History
* Track and persist:
  * Sessions (timestamp, reps, duration, source = auto/manual-adjusted).
  * Daily/weekly/monthly aggregates.
  * Streak state (current streak, longest streak).
* Dashboard shows:
  * Today’s total, week total, month total.
  * Goal completion status.
  * Recent sessions list.
* Analytics view:
  * Charts for last 7/30 days and monthly totals (bar/line chart).
  * Empty states when no data exists.

### D. Streaks + Vacation/Sickness Mode (No Streak Break)
* Maintain a **daily streak** based on meeting the daily goal (or a configurable minimum, default = daily goal).
* Add **Vacation/Sickness Mode**:
  * User can enable manually for a date range (start/end) or open-ended until turned off.
  * Optional reason label: `Vacation` or `Sickness` (for display only).
* Streak rules:
  * Days in vacation/sickness mode are **excluded** from streak evaluation (they neither break nor increment the streak).
  * On return, streak continues from the last active non-exempt day.
  * If the user completes the daily goal on an exempt day, reps still count toward goals/history (streak handling should be deterministic and documented).
* Show a visible banner/status when mode is active.

---

## 3. Recommended Tech Stack (Modern Flutter)

### Project Baseline
* **Flutter** (latest stable) with **Dart 3**.
* Platforms: Android + iOS (camera-first; Android MVP priority if needed).
* Project structure: feature-first, layered.

```text
lib/
  app/                # app bootstrap, router, theme
  core/               # shared utils, constants, errors, widgets
  features/
    workout/          # camera session, rep detection, session UI
    goals/            # goal settings and progress logic
    history/          # session history and analytics
    settings/         # vacation mode, preferences
  data/
    db/               # Drift database, tables, DAOs
    repositories/     # repository implementations
  domain/
    models/           # entities/value objects
    services/         # streak/goal/rep-counting pure logic
```

### Libraries (preferred)
* **State management:** `flutter_riverpod` (or `riverpod` + `flutter_riverpod`) for reactive, testable state.
* **Routing:** `go_router`.
* **Camera:** `camera` plugin.
* **Face detection (on-device):** `google_mlkit_face_detection`.
* **Local database:** `drift` + `drift_flutter` (SQLite, type-safe queries, migrations).
* **Local settings/simple flags:** `shared_preferences` (or Drift settings table; pick one source of truth—prefer Drift for consistency).
* **Charts:** `fl_chart`.
* **Models/immutability:** `freezed` + `json_serializable` (optional but recommended).
* **Functional utils:** `collection`, `intl`.
* **Testing:** `flutter_test`, `mocktail`.

> Notes:
> - Keep ML processing on-device. Do not add cloud vision APIs.
> - Prefer deterministic, unit-tested domain logic for streaks/goals/rep counting.

---

## 4. Data Model & Persistence

Use **Drift (SQLite)** as the primary store for sessions and settings.

### Tables
1. **workout_sessions**
   * `id` (TEXT/UUID, PK)
   * `started_at` (DateTime)
   * `ended_at` (DateTime)
   * `rep_count` (int)
   * `duration_seconds` (int)
   * `status` (`completed` | `discarded`)
   * `notes` (nullable text)

2. **daily_totals** (optional materialized/cache table; can also be derived)
   * `date` (DATE, PK, local)
   * `total_reps` (int)
   * `goal_met` (bool)

3. **goals**
   * `id` (singleton row)
   * `daily_target` (int)
   * `weekly_target` (int)
   * `monthly_target` (int)
   * `updated_at` (DateTime)

4. **streak_state**
   * `id` (singleton row)
   * `current_streak` (int)
   * `longest_streak` (int)
   * `last_counted_date` (nullable DATE)

5. **vacation_periods**
   * `id` (UUID, PK)
   * `start_date` (DATE)
   * `end_date` (nullable DATE; null = active until turned off)
   * `mode` (`vacation` | `sickness`)
   * `created_at` (DateTime)

6. **app_settings** (if not using shared_preferences)
   * `key` (PK), `value`

### Persistence Rules
* Write session + update aggregates in a single transaction.
* Recompute streak when:
  * a session is saved,
  * a vacation period is added/edited/removed,
  * goals change (only if streak definition depends on goal; be explicit).
* Keep a migration strategy from day one (Drift schema versioning).

---

## 5. App Screens & UX

1. **Onboarding / Permissions**
   * Explain camera usage (on-device processing).
   * Request camera permission.
   * Quick setup: daily/weekly/monthly goals.

2. **Home / Dashboard**
   * Today/Week/Month progress rings/cards.
   * Current streak and longest streak.
   * Vacation/Sickness mode banner (if active).
   * Primary CTA: **Start Push-Up Session**.

3. **Workout Session Screen (Camera)**
   * Camera preview + face detection overlay (optional bounding box).
   * Big rep counter, session timer, phase indicator.
   * Controls: Start/Pause/Resume/Finish, manual +/-.
   * **Pause/Rest timer control** (default 1:00) with visible countdown, **+15s / -15s** adjustment buttons, and **Cancel** action.
   * Calibration hint and detection status.

4. **Session Summary**
   * Reps counted, duration, time.
   * “Add to totals” confirmation (or auto-saved on finish with undo option).

5. **History / Analytics**
   * Calendar/list of sessions.
   * Charts (7/30 days, monthly).
   * Filters by date range.

6. **Goals & Settings**
   * Edit daily/weekly/monthly goals.
   * Manage vacation/sickness mode (date range, reason, end now).
   * Toggle sound/haptics, sensitivity/calibration reset.

### UX/Design Notes
* Modern, clean layout with strong contrast and large tap targets.
* Distinct visual states for `Counting`, `Rest Timer`, `Paused`, `No Face`, `Calibrating`.
* Smooth animated progress updates (counter pop, progress ring, pause-timer countdown).
* Works in portrait; handle camera aspect ratios safely.

---

## 6. Push-Up Detection Logic (Core Technical Design)

### Detection Pipeline
1. Capture frames from `camera` stream (throttled/frame sampling for performance).
2. Run `google_mlkit_face_detection` to get face bounding box / landmarks.
3. Compute a distance proxy (e.g., bounding box height/area relative to frame; larger = closer).
4. Smooth signal (moving average / exponential smoothing) to reduce jitter.
5. Feed smoothed value into a **rep state machine**.

### Rep State Machine (MVP)
* States: `idle` → `calibrating` → `up` ↔ `down` → `rep_counted` (transient).
* Calibration:
  * Collect baseline `upPosition` for 1–2 seconds while user holds top plank.
  * Set `downThreshold = baseline * (1 + deltaDown)` and `upThreshold = baseline * (1 + deltaUp)`.
* Counting:
  * Transition to `down` when metric exceeds down threshold.
  * Transition to `up` when metric returns below up threshold after being `down`.
  * Increment rep on valid `down -> up` completion.
* Guards:
  * Minimum time between reps (debounce) to avoid double counts.
  * Minimum down-hold / amplitude to ignore tiny head nods.
  * Ignore frames with no face / low confidence for counting (pause state machine).

### Robustness & Safety
* Show calibration quality indicator and allow recalibration.
* Provide sensitivity setting (Easy/Normal/Strict) that adjusts thresholds.
* Keep all processing local; no image storage by default.
* Handle camera lifecycle (pause/resume app, backgrounding) safely.

---

## 7. Goals, Aggregation & Streak Logic

### Goal Progress
* Compute totals from sessions by local date range:
  * Daily: selected day.
  * Weekly: ISO week (or locale-consistent week; pick and document, default ISO).
  * Monthly: calendar month.
* Update progress in real time when a session is saved.

### Streak Rules (deterministic)
* A “countable day” is a day not covered by vacation/sickness mode.
* A countable day is **successful** if `daily_total >= daily_target`.
* `current_streak` counts consecutive successful countable days ending at today (or yesterday if today not yet successful and not exempt).
* Exempt days are skipped during streak evaluation.
* `longest_streak` updates whenever `current_streak` exceeds it.

### Vacation/Sickness Mode
* Stored as date ranges; support:
  * Start today / custom start date.
  * End date or “until I turn it off”.
* Overlapping ranges should be merged/validated.
* UI clearly shows mode state and affected dates.

---

## 8. Architecture & State Management

### Recommended Pattern
* **Presentation:** Flutter widgets + Riverpod providers/controllers.
* **Domain:** pure Dart services for rep counting, streaks, goal calculations (unit-test heavy).
* **Data:** repositories backed by Drift DAOs.

### Key Providers/Controllers
* `cameraControllerProvider` / session controller (camera lifecycle + ML stream).
* `repCounterProvider` (state machine: phase, reps, confidence, calibration).
* `workoutPauseTimerProvider` (rest timer state: remaining time, default 60s, +/-15s adjustment, cancel/complete).
* `goalsProvider` (CRUD for goals).
* `progressProvider` (daily/weekly/monthly totals).
* `streakProvider` (current/longest streak).
* `vacationModeProvider` (active range, CRUD).
* `historyProvider` (paged session list / chart data).

### Error Handling
* Typed failures for permission denied, camera unavailable, ML init failure.
* User-visible recovery actions (open settings, retry, switch camera if available).

---

## 9. Testing & Quality

* **Unit tests (required):**
  * Rep state machine (valid rep, noise, double-count prevention, no-face pauses).
  * Pause/rest timer logic (default 60s, +15s/-15s bounds, cancel, completion behavior, detection paused while resting).
  * Streak calculator (vacation/sickness gaps, overlapping ranges, boundary dates).
  * Goal aggregation (day/week/month boundaries).
* **Widget tests:**
  * Dashboard progress rendering.
  * Goal settings validation.
  * Vacation mode banner and date-range form.
  * Workout screen pause timer controls (+15s/-15s, cancel, countdown display).
* **Integration/manual tests:**
  * Real-device camera session (lighting/distance variations).
  * Pause timer during active session (no reps counted while resting, resumes correctly).
  * App lifecycle (background/resume during session and during pause timer).
  * Permission denied / revoked flows.
* **Performance:**
  * Throttle ML inference (e.g., process every Nth frame / target FPS).
  * Avoid rebuilding entire screen on every frame; isolate rep counter state.

---

## 10. Milestones (Suggested)

1. **Project setup & foundations**
   * Create Flutter app, theme, routing, Riverpod, Drift schema/migrations.
2. **Domain logic**
   * Implement goal aggregation + streak calculator + vacation mode rules with unit tests.
3. **Camera & rep counting MVP**
   * Camera preview, ML Kit face detection, calibration, rep state machine, session UI.
4. **Persistence & dashboard**
   * Save sessions, compute totals, show dashboard progress and streaks.
5. **History & analytics**
   * Session list and `fl_chart` charts with empty states.
6. **Polish & hardening**
   * Permission UX, lifecycle handling, sensitivity tuning, accessibility, tests.

---

## 11. Acceptance Criteria (MVP)
* User can start a camera session and complete push-ups with **automatic rep counting** based on face distance changes.
* User can manually correct count and save a session.
* During an active workout, user can trigger a **pause/rest timer** (default 1:00) with **+15s/-15s** adjustment and **cancel**; rep counting is paused while the timer runs.
* User can set **daily, weekly, and monthly goals** and see progress toward each.
* App tracks session history and updates streaks/totals correctly.
* User can enable **vacation/sickness mode** for a period; streak is not broken for exempt days.
* Data persists locally and reloads correctly after app restart.
* Core logic (rep counting rules, pause timer, streaks, aggregations) is covered by unit tests.
