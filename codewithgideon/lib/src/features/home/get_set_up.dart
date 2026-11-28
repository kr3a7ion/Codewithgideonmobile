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

/// First-week checklist on Today for a newly paid student, the same as the
/// website's "Get set up". Hides itself when done or dismissed.
class GetSetUpCard extends ConsumerStatefulWidget {
  const GetSetUpCard({super.key, required this.snapshot});

  final StudentDashboardSnapshot snapshot;

  @override
  ConsumerState<GetSetUpCard> createState() => _GetSetUpCardState();
}

class _GetSetUpCardState extends ConsumerState<GetSetUpCard> {
  Set<String> _ticks = {};
  bool _loaded = false;

  String get _key => 'cwg_getting_started_${widget.snapshot.profile.uid}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _ticks = (prefs.getStringList(_key) ?? const []).toSet();
    } catch (_) {
      // Ticks are a nicety; start empty if storage isn't available.
    }
    if (mounted) setState(() => _loaded = true);
  }

  Future<void> _mark(String step) async {
    setState(() => _ticks = {..._ticks, step});
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_key, _ticks.toList());
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = widget.snapshot;
    if (!_loaded ||
        snapshot.hasAnyPending ||
        snapshot.paidWeeks == 0 ||
        _ticks.contains('dismissed')) {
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
          done: _ticks.contains('group'),
          onTap: () {
            _mark('group');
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
          done: _ticks.contains('calendar'),
          onTap: () {
            _mark('calendar');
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
          done: progress.values.any((item) => item.completed),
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
                  onPressed: () => _mark('dismissed'),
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
            for (final step in steps)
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
