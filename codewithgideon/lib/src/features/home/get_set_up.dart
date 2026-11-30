import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_controls.dart';
import '../cohorts/presentation/session_status.dart';
import '../community/models/mentor_request_model.dart';
import '../community/state/community_spaces_provider.dart';
import '../community/state/mentor_request_provider.dart';
import '../recorded/data/watch_progress_repository.dart';
import 'models/student_dashboard_snapshot.dart';
import 'state/dashboard_provider.dart';

String _ticksKey(String uid) => 'cwg_getting_started_$uid';

/// Steps the student ticked (joined the group, added a class to the
/// calendar) or dismissed, kept on the phone.
final setUpTicksProvider = FutureProvider.autoDispose
    .family<Set<String>, String>((ref, uid) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        return (prefs.getStringList(_ticksKey(uid)) ?? const []).toSet();
      } catch (_) {
        // Ticks are a nicety; start empty if storage isn't available.
        return <String>{};
      }
    });

/// Ticks a Get set up step wherever the student does it: on Today, on a
/// class page, or in Chat.
Future<void> markSetUpStep(BuildContext context, String step) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final uid = container.read(dashboardSnapshotProvider).value?.profile.uid;
  if (uid == null) return;
  try {
    final prefs = await SharedPreferences.getInstance();
    final ticks = {...?prefs.getStringList(_ticksKey(uid)), step};
    await prefs.setStringList(_ticksKey(uid), ticks.toList());
  } catch (_) {}
  container.invalidate(setUpTicksProvider(uid));
}

/// First-week checklist on Today for a newly paid student, the same as the
/// website's "Get set up". Hides itself when done or dismissed.
class GetSetUpCard extends ConsumerWidget {
  const GetSetUpCard({super.key, required this.snapshot});

  final StudentDashboardSnapshot snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ticks = ref.watch(setUpTicksProvider(snapshot.profile.uid)).value;
    if (ticks == null ||
        snapshot.hasAnyPending ||
        snapshot.paidWeeks == 0 ||
        ticks.contains('dismissed')) {
      return const SizedBox.shrink();
    }

    final spaces = ref
        .watch(communitySpacesProvider)
        .maybeWhen(data: (items) => items, orElse: () => const []);
    final group = spaces
        .where((space) => (space.roomUrl ?? '').trim().isNotEmpty)
        .firstOrNull;
    final messages = ref
        .watch(
          mentorRequestsProvider(
            const MentorConversationQuery(
              sessionId: null,
              conversationId: null,
            ),
          ),
        )
        .maybeWhen(data: (items) => items, orElse: () => <MentorChatMessage>[]);
    final progress = ref
        .watch(watchProgressProvider)
        .maybeWhen(
          data: (items) => items,
          orElse: () => const <String, WatchProgress>{},
        );
    final next = snapshot.nextSession;

    final steps = <_Step>[
      if (group != null)
        _Step(
          icon: Icons.groups_outlined,
          label: 'Join ${group.title.trim().isEmpty ? 'your cohort group' : group.title}',
          done: ticks.contains('group'),
          onTap: () {
            markSetUpStep(context, 'group');
            launchUrl(
              Uri.parse(group.roomUrl!.trim()),
              mode: LaunchMode.externalApplication,
            );
          },
        ),
      if (next != null)
        _Step(
          icon: Icons.event_available_outlined,
          label: 'Add your next class to your calendar',
          done: ticks.contains('calendar'),
          onTap: () {
            markSetUpStep(context, 'calendar');
            launchUrl(
              addToCalendarUri(next),
              mode: LaunchMode.externalApplication,
            );
          },
        ),
      _Step(
        icon: Icons.chat_bubble_outline_rounded,
        label: 'Say hi to Gideon in Chat',
        done: messages.any((message) => message.isMine),
        onTap: () => context.go('/community'),
      ),
      if (snapshot.recordedSessions.isNotEmpty)
        _Step(
          icon: Icons.play_circle_outline_rounded,
          label: 'Watch your first recording',
          // Opening a recording counts; finishing it isn't required.
          done: progress.isNotEmpty,
          onTap: () => context.go('/classes'),
        ),
    ];
    final done = steps.where((step) => step.done).length;
    if (steps.isEmpty || done == steps.length) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final muted = theme.brightness == Brightness.dark
        ? AppColors.darkMutedForeground
        : AppColors.mutedForeground;
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: AppCard(
        radius: 24,
        padding: const EdgeInsets.fromLTRB(18, 16, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Get set up',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        '$done of ${steps.length} done',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Hide this checklist',
                  onPressed: () => markSetUpStep(context, 'dismissed'),
                  icon: Icon(Icons.close_rounded, color: muted, size: 20),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 8, 10, 6),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: done / steps.length,
                  minHeight: 6,
                  color: AppColors.teal,
                  backgroundColor: AppColors.teal.withValues(alpha: 0.12),
                ),
              ),
            ),
            // Done steps leave the list; the count above keeps the tally.
            for (final step in steps.where((step) => !step.done))
              InkWell(
                onTap: step.onTap,
                borderRadius: BorderRadius.circular(14),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 14,
                        backgroundColor: step.done
                            ? AppColors.teal
                            : AppColors.teal.withValues(alpha: 0.1),
                        child: Icon(
                          step.done ? Icons.check_rounded : step.icon,
                          size: 16,
                          color: step.done ? Colors.white : AppColors.teal,
                        ),
                      ),
                      const Gap(12),
                      Expanded(
                        child: Text(
                          step.label,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: step.done ? muted : null,
                            decoration: step.done
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Step {
  const _Step({
    required this.icon,
    required this.label,
    required this.done,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool done;
  final VoidCallback onTap;
}
