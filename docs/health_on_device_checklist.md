# Health integration on-device verification checklist

Status: **pending physical device verification**.

Automated tests and `flutter analyze` pass in the development environment, but
this environment cannot exercise real HealthKit or Health Connect permission
sheets, platform data stores, or app-review intents. Do not mark the milestone
complete for release until this checklist is executed on physical hardware and
the release notes/store review notes are updated with the verified build
numbers.

Record device model, OS version, Health Connect version (Android), app build,
tester, and date for each platform.

## iOS (physical iPhone, iOS 15+)

- [ ] Confirm the signed app contains `com.apple.developer.healthkit` and the
      provisioning profile/App ID has HealthKit enabled; on a clean install,
      the app should be named **PushUp Tracker** in system settings.
- [ ] Fresh install with no HealthKit permission: launch the app and confirm no
      health prompt appears; Settings → Health shows set up/off state.
- [ ] Open setup: value/privacy copy is shown, privacy policy link opens the
      in-app policy screen and back returns to setup.
- [ ] Continue to readiness and permissions: system HealthKit sheet lists Heart
      Rate read access (no workout write access before export is enabled).
- [ ] Allow: connection test reads recent samples or shows no-data guidance; on
      a watch with recent heart-rate data it reports source and sample count.
- [ ] Deny: recovery guidance appears with **Open Health app** and no prompt
      loop; integration state is recoverable after granting in iOS Settings.
- [ ] Complete a workout while an Apple Watch recorded a workout/heart rate:
      history tile shows average HR, detail sheet shows summary and sparkline,
      and the samples lie inside the workout start/end window.
- [ ] Complete a workout without watch data: honest no-data state appears and
      retries stop after the 1h/6h/24h schedule.
- [ ] Lock the iPhone during a read: retryable "Unlock your iPhone" message is
      shown; retry succeeds after unlock.
- [ ] Revoke access in Health settings: next refresh/test shows permission
      needed and no timer retry loop.
- [ ] Enable **Save workouts to Apple Health**: HealthKit requests Workouts
      write access only when toggled; denying rolls the switch back with
      guidance.
- [ ] With export enabled and write access granted: complete a workout and
      confirm a Functional Strength Training workout appears in Apple Health
      with the correct start/end, sync metadata (title is written on Android only),
      and no fabricated energy or heart-rate samples. Confirm navigation/completion snackbar is not blocked.
- [ ] Retry/relaunch export: confirm a written workout is not duplicated in
      Apple Health; failed export retries after reconnecting.
- [ ] Complete a workout with no reps (discard): nothing is exported or synced.
- [ ] Export with heart-rate reading turned off still saves the workout.
- [ ] **Sync past workouts** fills missing summaries within the last 30 days
      and reports progress.
- [ ] **Clear imported heart rate data** asks for confirmation, removes local
      heart-rate summaries/chart samples, leaves workouts and Apple Health data
      intact.
- [ ] Revoke the HealthKit capability/permission in iOS Settings and verify no
      startup prompt/regression.

## Android (physical device; Android 14+ built-in and Android 9–13 with Health Connect)

- [ ] Fresh install / Android 14+: confirm no health prompt at launch or on
      workout completion with integration off.
- [ ] Android 9–13 without Health Connect: setup explains install requirement
      and **Install Health Connect** opens Play Store listing; **Check again**
      recovers after install.
- [ ] **Update Health Connect** flow appears when Health Connect needs update
      and opens Play Store.
- [ ] Work profile/private space or unsupported device: Health section is hidden
      or explains unavailability; rest of app works normally.
- [ ] Setup value/privacy copy and in-app privacy policy link open correctly.
- [ ] Permission sheet requests Heart Rate read access only; no history
      permission (`READ_HEALTH_DATA_HISTORY`) is requested.
- [ ] Grant heart rate only: status shows connected/ready and connection test
      behaves as expected; grant nothing/deny: permission-needed state with
      recovery guidance, no loop.
- [ ] Complete a workout with a Wear OS watch or strap recording HR: average
      and detail sparkline appear; samples are constrained to `[startedAt,
      endedAt]`.
- [ ] Complete a workout without HR: no-data guidance appears and retry
      schedule stops.
- [ ] Revoke heart-rate permission in Health Connect → App permissions →
      PushUp Tracker: next settings refresh/sync reflects permission needed.
- [ ] Enable **Save workouts to Health Connect**: permission sheet adds Exercise
      write only after toggle; denial rolls back switch with guidance.
- [ ] Complete a workout with export enabled: Exercise Session/CALISTHENICS
      entry with title "Push-up workout" and correct window appears in Health
      Connect; no energy/distance/HR samples are fabricated; completion is not
      blocked.
- [ ] Relaunch/retry: no duplicate Exercise Session records for a written
      session; failed write retries with same session id.
- [ ] Export works with heart-rate reading off; discarded workout does not
      export.
- [ ] `Sync past workouts`, progress reporting, and **Clear imported heart rate
      data** behave as on iOS and do not delete Health Connect records.
- [ ] Verify the permissions-rationale intent
      (`androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE`) opens the app's
      privacy policy/usage explanation.
- [ ] Verify `ViewPermissionUsageActivity` alias (`ACTION_VIEW_PERMISSION_USAGE`
      with `HEALTH_PERMISSIONS` category) opens the privacy policy screen.
- [ ] Kill/relaunch app and verify (without missing permission) the initial
      route is normal; verify integration remains off if never enabled.

## Cross-platform / regression checklist

- [ ] Same settings labels and behavior apart from provider names.
- [ ] Dark mode, light mode, large text/font scale, and landscape layouts do not
      clip health controls or privacy policy text.
- [ ] Camera counting, voice counting, manual counting, rest timer, goals,
      streaks and vacation mode have no regressions when health is on or off.
- [ ] Denied/unavailable/locked states never crash or prompt repeatedly.
- [ ] No health data appears in logs, exported backups, or network traffic
      (verify with proxy/network inspection).
- [ ] Workout completion navigation remains immediate while health reads or
      writes are slow/hanging.
- [ ] App Store and Play review notes are updated with tested build/device
      details; release notes reflect actual behavior.
