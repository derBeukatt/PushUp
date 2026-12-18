# App Store and Google Play review notes — health permissions

These notes describe the health integration for reviewers. Keep them in sync
with the app's behavior and with `lib/features/settings/presentation/privacy_policy_screen.dart`.

## Common privacy model

- Health data is used only to display workout heart-rate stats and, optionally,
  to save completed workouts to the platform health store.
- Data is processed on-device. PushUp Tracker has no server upload for health
  data and does not use health data for advertising or sell it.
- The integration is off by default. No health permission prompt appears at
  launch, during onboarding, or when completing a workout unless the user
  explicitly enabled the integration/setup.
- The in-app privacy policy is at **Settings → About → Privacy policy**, linked
  from the setup sheet, and is the target of Android's Health Connect rationale
  and permission-usage alias.
- Read heart rate is used only within the completed workout's wall-clock
  window `[startedAt, endedAt]`; this is not a general health dashboard or
  trend feature.

## Apple App Store / TestFlight review notes

### Capabilities and Info.plist

- HealthKit capability and entitlement are present
  (`ios/Runner/Runner.entitlements`, `CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements`).
- `NSHealthShareUsageDescription`: "PushUp Tracker reads your heart rate for
  the time window of a workout so you can see how hard you worked."
- `NSHealthUpdateUsageDescription`: "PushUp Tracker can save completed
  push-up workouts to Apple Health."
- Deployment target: iOS 15.0.
- HealthKit types used:
  - Read: Heart Rate (`HKQuantityTypeIdentifierHeartRate`).
  - Optional write: Workouts (`HKWorkoutType`, activity type
    `HKWorkoutActivityTypeFunctionalStrengthTraining`) only after the user
    enables **Save workouts to Apple Health**.
- Workout metadata uses `HKMetadataKeySyncIdentifier`/`HKMetadataKeySyncVersion`
  with the local session id for idempotent retries.

### Reviewer steps (physical iPhone recommended)

1. Launch the app and finish setup. Confirm no health permission prompt appears
   and Settings → Health shows the integration off/not connected until opened.
2. Open **Settings → Health → Set up**. Step 1 explains data use and links to
   the in-app privacy policy. Tap Continue.
3. Grant Heart Rate read access on the HealthKit sheet and complete the
   connection test. If no recent heart rate exists, the app explains both
   permission and Apple Watch sync possibilities without looping prompts.
4. Open **Settings → Health → Manage** and enable **Save workouts to Apple
   Health**. Confirm the HealthKit sheet requests only Workouts write access in
   addition to the already-requested Heart Rate read access.
5. Complete a manual workout in the app. Confirm the workout is saved locally,
   navigation is not blocked, and the workout appears in Apple Health as
   Functional Strength Training when export is enabled. Delete/no reps should
   not export.
6. Deny access in iOS Settings → Privacy & Security → Health → PushUp Tracker
   and reopen Health settings; confirm recovery guidance and no re-prompt loop.
   Confirm heart rate never changes reps, goals or streaks.

### Review contact / notes

- No account or login is required.
- The app has no health-data server component; all health data stays in the
  local SQLite database and Apple Health.
- Use the developer contact details on the App Store listing for privacy
  questions.

## Google Play / Health Connect review notes

### Manifest and policy requirements

- Permissions declared:
  - `android.permission.health.READ_HEART_RATE`
  - `android.permission.health.WRITE_EXERCISE`
- No `READ_EXERCISE`, `READ_HEALTH_DATA_HISTORY`, or other health permissions
  are declared. Backfill is limited to the app's own 30-day sync window and
  does not use the Health Connect history permission.
- `MainActivity` extends `FlutterFragmentActivity` and declares the
  `androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE` intent filter.
- The exported `ViewPermissionUsageActivity` activity alias handles
  `android.intent.action.VIEW_PERMISSION_USAGE` with category
  `android.intent.category.HEALTH_PERMISSIONS` and opens the in-app privacy
  policy on `/privacy`.
- Queries include Health Connect (`com.google.android.apps.healthdata`) and the
  rationale intent.
- Health Connect is used instead of Google Fit. Android 9–13 require the Health
  Connect app; Android 14+ has it built in. Work profiles/private spaces where
  Health Connect is unavailable hide the integration with an explanation.
- `compileSdk = 37` and `minSdk = 28`.

### Health Connect data types and use

- Read: Heart Rate (`HeartRateRecord`) during each completed workout's exact
  wall-clock window.
- Optional write: Exercise Session (`ExerciseSessionRecord`, exercise type
  `CALISTHENICS`) with title "Push-up workout", start/end times, and session id
  as `clientRecordId` (`clientRecordVersion = 1`). No active energy, distance or
  heart-rate records are written.
- Workouts write permission is requested only after the user enables
  **Save workouts to Health Connect**; heart-rate read is requested in setup.
  Both are optional and can be revoked at any time.
- Imported heart-rate samples are stored locally for history display and can be
  deleted with **Clear imported heart rate data** without affecting workouts.

### Reviewer steps

1. Install on an Android 14+ device with Health Connect (also test with the
   Health Connect app installed on Android 9–13 if available). Confirm the
   Health settings section is hidden on web/desktop and unsupported profiles.
2. Confirm launch and workout completion do not prompt for health permissions
   while integration is off.
3. Open **Settings → Health → Set up**; read the privacy copy and open the
   privacy policy link. Continue through platform readiness and permissions.
   Confirm the Health Connect sheet asks for Heart rate read (not history) and
   no write permission by default.
4. Complete the connection test; verify no-data and permission-denied states
   show recovery guidance and a way to open Health Connect/settings.
5. In **Manage**, enable **Save workouts to Health Connect** and confirm the
   permission sheet includes Exercise write. Complete a manual workout and
   confirm it appears in Health Connect without duplicate entries on retry.
6. Revoke a permission in Health Connect → App permissions → PushUp Tracker and
   verify the app reflects it on the next check/sync without re-prompting in a
   loop.
7. Verify the `VIEW_PERMISSION_USAGE` alias and the Health Connect permission
   rationale intent open the in-app privacy policy screen.

## Data safety / privacy questionnaire reminders

- Health data is collected locally on-device for app functionality; it is not
  shared with third parties or used for advertising.
- Users can delete imported heart-rate data in-app; uninstalling removes the
  local database. Data written to Apple Health/Health Connect is managed by
  those platforms and is not deleted by PushUp Tracker.
- Camera rep counting is on-device and records no video/images. Speech
  recognition uses the system speech service; transcripts are transient and
  not stored.
