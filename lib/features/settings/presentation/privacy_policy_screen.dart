import 'package:material_ui/material_ui.dart';

/// In-app privacy policy, also shown by the Android Health Connect
/// `VIEW_PERMISSION_USAGE` activity alias and permission-rationale intent.
class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  static const _lastUpdated = 'December 18, 2026';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Privacy policy')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: [
            Text(
              'PushUp Tracker privacy policy',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Last updated $_lastUpdated',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            const _PolicySection(
              icon: Icons.lock_outline_rounded,
              title: 'Your workouts stay on this device',
              body:
                  'PushUp Tracker stores your push-up sessions, goals, '
                  'streaks, vacation periods and preferences locally in an '
                  'on-device database. The app does not sell your data, does '
                  'not use it for advertising and does not upload workouts to '
                  'a server.',
            ),
            const _PolicySection(
              icon: Icons.favorite_outline_rounded,
              title: 'Heart rate from Apple Health and Health Connect',
              body:
                  'If you turn on the health integration, PushUp Tracker reads '
                  'heart-rate samples recorded during each workout window '
                  '(from the workout start time to the end time) from Apple '
                  'Health on iOS or Health Connect on Android. Samples are '
                  'filtered to that exact window, aggregated into a summary '
                  'and downsampled chart series, and stored only in this app. '
                  'Heart rate is shown in workout history and details and '
                  'never changes rep counts, goals or streaks.',
            ),
            const _PolicySection(
              icon: Icons.upload_outlined,
              title: 'Optional workout export',
              body:
                  'If you enable "Save workouts to Apple Health" or "Save '
                  'workouts to Health Connect", PushUp Tracker writes each '
                  'completed workout as a strength-training session with its '
                  'start time and end time (and a title on Android). Export '
                  'is optional, is off by default and does not add heart-rate '
                  'data. You can turn it off at any time; any workouts already '
                  'saved to Apple Health or Health Connect are managed by '
                  'those apps and are not deleted by PushUp Tracker.',
            ),
            const _PolicySection(
              icon: Icons.tune_rounded,
              title: 'Permissions you control',
              body:
                  'Health permissions are requested only after you open the '
                  'Health integration setup and choose to continue. The app '
                  'asks only for the data it uses: heart-rate read access, '
                  'and exercise write access only when you enable workout '
                  'export. You can revoke access at any time in Apple Health '
                  '(Sharing → Apps → PushUp Tracker) or Health Connect '
                  '(App permissions → PushUp Tracker).',
            ),
            const _PolicySection(
              icon: Icons.delete_outline_rounded,
              title: 'Clearing imported health data',
              body:
                  'Settings → Health → Manage (or the setup sheet) includes '
                  '"Clear imported heart rate data". This removes heart-rate '
                  'summaries and chart samples stored by PushUp Tracker on '
                  'this device. It does not delete your workouts or anything '
                  'stored in Apple Health or Health Connect. Uninstalling the '
                  'app also removes the local database.',
            ),
            const _PolicySection(
              icon: Icons.videocam_outlined,
              title: 'Camera, microphone and speech',
              body:
                  'Camera rep counting runs on-device using face detection; '
                  'no video or images are recorded, stored or uploaded. Voice '
                  'rep counting converts spoken numbers to text through the '
                  'system speech service. The app never records or stores '
                  'audio, and transcripts live only in memory briefly. '
                  'On-device speech recognition is preferred when the '
                  'language is downloaded; otherwise the system service may '
                  'use the network.',
            ),
            const _PolicySection(
              icon: Icons.health_and_safety_outlined,
              title: 'Platform services and contact',
              body:
                  'Apple Health, HealthKit, Health Connect and the system '
                  'speech recognizer are provided by Apple or Google under '
                  'their own privacy terms. PushUp Tracker only accesses them '
                  'after you grant permission. For privacy questions, use the '
                  'developer contact details on the app\'s App Store or '
                  'Google Play listing.',
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                'This policy describes the app\'s current health integration. '
                'If a future version changes how data is handled, this screen '
                'will be updated before that change ships.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PolicySection extends StatelessWidget {
  const _PolicySection({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 20, color: colors.onPrimaryContainer),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                const SizedBox(height: 4),
                Text(
                  body,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
