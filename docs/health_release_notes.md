# Health integration release notes

## User-facing summary (draft)

### Apple Health and Health Connect integration

PushUp Tracker can now show heart rate from your watch or chest strap for each
completed workout, and optionally save completed workouts to Apple Health or
Health Connect.

- **Opt-in and private by default.** The integration is off until you set it up
  in Settings → Health. No health permission is requested at app startup.
- **Heart rate in workout history.** After a workout, PushUp Tracker reads heart
  rate for that workout's exact start-to-end window, shows the average in the
  history tile and a summary + chart in the workout detail sheet. Heart rate
  never changes rep counts, goals or streaks.
- **Retrospective sync.** Sessions saved while the integration is off can be
  checked with **Sync past workouts** (last 30 days). Late wearable data is
  retried automatically in the foreground.
- **Honest empty states.** Short workouts or sessions where no watch/strap was
  recording show a clear "no heart rate found" state with guidance.
- **Optional workout export.** A separate switch saves completed workouts as
  strength-training sessions in Apple Health or Health Connect. It is off by
  default, asks for write permission only when enabled, does not fabricate
  active energy or heart-rate data, and never blocks workout completion.
- **Privacy controls.** **Clear imported heart rate data** removes heart-rate
  summaries and chart samples stored on this device without touching your
  workouts or the health apps. The in-app privacy policy is available under
  Settings → About and from the setup sheet.

### Compatibility

- **iOS:** Apple Health on iOS 15 and later.
- **Android:** Health Connect on Android 9 and later (built in on Android 14+;
  Android 9–13 require the Health Connect app from Google Play). Health Connect
  features are hidden in work profiles/private spaces or when Health Connect is
  unavailable.
- **Web/desktop:** health settings are hidden; the rest of the app is unchanged.

### Upgrade notes

- Local database migration v1/v2 → v3 is additive. Existing workouts, daily
  totals, goals, streaks, vacation/sickness periods and any imported heart-rate
  rows are preserved.
- No new permissions are requested until you open health setup and continue.
  Existing users start with the integration off.

## Internal verification status

- Automated unit, repository, migration and widget tests cover the health
  feature and workout export idempotency.
- Physical-device iOS/Android verification has **not** been completed in this
  environment. Complete `docs/health_on_device_checklist.md` on real hardware
  before shipping, and update these notes with the verified build numbers.
