import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/state/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_controls.dart';
import '../../core/widgets/app_scaffold.dart';
import '../../core/widgets/class_countdown.dart';
import '../../core/widgets/states/app_state_widgets.dart';
import '../../core/models/learning_models.dart';
import '../cohorts/models/cohort_session_model.dart';
import '../cohorts/presentation/session_status.dart';
import '../home/get_set_up.dart' show markSetUpStep;
import '../resources/open_resource.dart';
import 'learn_screen.dart' show openResources;

class ClassDetailsScreen extends ConsumerWidget {
  const ClassDetailsScreen({super.key, required this.classId});

  final String classId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashboardState = ref.watch(dashboardSnapshotProvider);

    return dashboardState.when(
      loading: () => const AppScreen(
        body: SafeArea(
          top: false,
          child: AppLoadingState(
            compact: true,
            title: 'Loading class details...',
            message: 'Pulling the latest session notes and access details.',
          ),
        ),
      ),
      error: (error, _) => AppScreen(
        body: SafeArea(
          top: false,
          child: AppErrorState(
            compact: true,
            title: 'Class unavailable',
            message: 'We could not load that class right now.',
            onRetry: () => ref.refresh(dashboardSnapshotProvider),
          ),
        ),
      ),
      data: (dashboard) {
        CohortSessionModel? session;
        for (final item in dashboard.unlockedSessions) {
          if (item.id == classId) {
            session = item;
            break;
          }
        }

        if (session == null) {
          return const AppScreen(
            body: SafeArea(
              top: false,
              child: AppEmptyState(
                title: 'Class unavailable',
                message:
                    'That session is no longer available in your unlocked class list.',
                icon: Icons.menu_book_outlined,
              ),
            ),
          );
        }

        final sessionResources = _classResourcesForSession(
          resources: dashboard.libraryResources,
          session: session,
          pathId: dashboard.path.id,
          courseId: dashboard.course.id,
        );

        final status = resolveSessionStatus(session);
        final theme = Theme.of(context);
        final isRecording =
            status.actionState == SessionActionState.watchRecording ||
            status.actionState == SessionActionState.awaitingRecording;
        final isAhead =
            !isRecording && session.startsAt.isAfter(DateTime.now());
        final current = session;

        return AppScreen(
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Semantics(
                          button: true,
                          label: 'Back',
                          child: InkWell(
                            onTap: () => context.pop(),
                            customBorder: const CircleBorder(),
                            child: CircleAvatar(
                              radius: 22,
                              backgroundColor: theme.cardColor,
                              child: Icon(
                                Icons.arrow_back_rounded,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const Gap(18),
                      Text(
                        'WEEK ${session.week} · ${isRecording ? 'RECORDING' : 'LIVE CLASS'}',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: AppColors.teal,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const Gap(6),
                      Text(
                        session.title,
                        style: theme.textTheme.displaySmall,
                      ),
                      const Gap(18),
                      AppCard(
                        radius: 24,
                        padding: const EdgeInsets.all(18),
                        shadow: AppShadows.card,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(
                                  Icons.schedule_rounded,
                                  size: 18,
                                  color: AppColors.teal,
                                ),
                                const Gap(10),
                                Expanded(
                                  child: Text(
                                    status.scheduleLabel,
                                    style: theme.textTheme.titleSmall
                                        ?.copyWith(fontWeight: FontWeight.w800),
                                  ),
                                ),
                              ],
                            ),
                            if (isAhead && !session.timeTba) ...[
                              const Gap(14),
                              ClassCountdown(to: session.startsAt),
                            ],
                            const Gap(14),
                            if (isAhead &&
                                status.actionState !=
                                    SessionActionState.joinLive)
                              AppButton(
                                label: 'Add to calendar',
                                leading: const Icon(
                                  Icons.event_available_outlined,
                                  color: Colors.white,
                                ),
                                onPressed: () =>
                                    _openCalendar(context, current),
                              )
                            else
                              AppButton(
                                label: _primaryActionLabel(session),
                                leading: Icon(
                                  _primaryActionIcon(session),
                                  color: Colors.white,
                                ),
                                onPressed: _primaryAction(
                                  context: context,
                                  session: session,
                                ),
                              ),
                            if (isAhead) ...[
                              const Gap(10),
                              Row(
                                children: [
                                  Icon(
                                    Icons.info_outline_rounded,
                                    size: 14,
                                    color: _muted(context),
                                  ),
                                  const Gap(6),
                                  Expanded(
                                    child: Text(
                                      'The Join button appears 15 minutes before class.',
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(color: _muted(context)),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      const Gap(16),
                      AppCard(
                        radius: 24,
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isAhead ? 'Before class' : 'Class notes',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const Gap(8),
                            Text(
                              session.notes.trim().isEmpty
                                  ? 'Gideon has not added notes for this class yet.'
                                  : session.notes.trim(),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                height: 1.55,
                              ),
                            ),
                            for (final resource in sessionResources) ...[
                              const Gap(10),
                              InkWell(
                                onTap: () =>
                                    openCourseResource(context, resource),
                                borderRadius: BorderRadius.circular(16),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 12,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.teal.withValues(
                                      alpha: 0.1,
                                    ),
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.description_outlined,
                                        size: 18,
                                        color: AppColors.teal,
                                      ),
                                      const Gap(12),
                                      Expanded(
                                        child: Text(
                                          resource.name,
                                          style: theme.textTheme.labelLarge
                                              ?.copyWith(
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                      ),
                                      const Icon(
                                        Icons.open_in_new_rounded,
                                        size: 16,
                                        color: AppColors.teal,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                            if (sessionResources.isEmpty) ...[
                              const Gap(6),
                              TextButton(
                                onPressed: () => openResources(context),
                                style: TextButton.styleFrom(
                                  foregroundColor: AppColors.teal,
                                  padding: EdgeInsets.zero,
                                ),
                                child: const Text('Browse all resources'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                // Ask Gideon about this class.
                SafeArea(
                  top: false,
                  minimum: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: InkWell(
                    onTap: () => context.push('/mentor/${current.id}'),
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(18, 6, 6, 6),
                      decoration: BoxDecoration(
                        color: theme.cardColor,
                        borderRadius: BorderRadius.circular(999),
                        boxShadow: AppShadows.card,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              isAhead
                                  ? 'Ask Gideon before class'
                                  : 'Ask Gideon about this class',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: _muted(context),
                              ),
                            ),
                          ),
                          const CircleAvatar(
                            radius: 22,
                            backgroundColor: AppColors.teal,
                            child: Icon(
                              Icons.send_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

Future<void> _openCalendar(
  BuildContext context,
  CohortSessionModel session,
) async {
  unawaited(markSetUpStep(context, 'calendar'));
  var opened = false;
  try {
    opened = await launchUrl(
      addToCalendarUri(session),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {
    opened = false;
  }
  if (!opened && context.mounted) {
    showAppSnackBar(context, 'Could not open your calendar.');
  }
}

Future<void> _openJoinLink(BuildContext context, String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null) {
    showAppSnackBar(context, 'The join link is not valid yet.');
    return;
  }
  if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
    if (!context.mounted) return;
    showAppSnackBar(context, 'Could not open the join link right now.');
  }
}

List<CourseResource> _classResourcesForSession({
  required List<CourseResource> resources,
  required CohortSessionModel session,
  required String pathId,
  required String courseId,
}) {
  return resources.where((resource) {
    final pathMatches =
        resource.pathId.trim().isEmpty || resource.pathId == pathId;
    final courseMatches =
        resource.courseId.trim().isEmpty || resource.courseId == courseId;
    final sessionMatches = resource.sessionId == session.id;
    return pathMatches && courseMatches && sessionMatches;
  }).toList();
}

String _primaryActionLabel(CohortSessionModel session) {
  final status = resolveSessionStatus(session);
  return switch (status.actionState) {
    SessionActionState.watchRecording => 'Watch recording',
    SessionActionState.joinLive => 'Join class',
    SessionActionState.startsSoon => 'Class starts soon',
    SessionActionState.awaitingRecording => 'Recording coming soon',
    SessionActionState.awaitingJoinLink => 'Join link coming soon',
  };
}

IconData _primaryActionIcon(CohortSessionModel session) {
  final status = resolveSessionStatus(session);
  return switch (status.actionState) {
    SessionActionState.watchRecording => Icons.play_circle_rounded,
    SessionActionState.joinLive => Icons.videocam_rounded,
    SessionActionState.startsSoon => Icons.timer_rounded,
    SessionActionState.awaitingRecording => Icons.arrow_back_rounded,
    SessionActionState.awaitingJoinLink => Icons.arrow_back_rounded,
  };
}

VoidCallback? _primaryAction({
  required BuildContext context,
  required CohortSessionModel session,
}) {
  final status = resolveSessionStatus(session);
  if (status.actionState == SessionActionState.watchRecording) {
    return () => context.push('/recorded/${session.id}');
  }
  if (status.actionState == SessionActionState.joinLive) {
    return () => _openJoinLink(context, session.joinUrl);
  }
  // Nothing to do yet: the button shows what's coming.
  return null;
}

Color _muted(BuildContext context) {
  return Theme.of(context).brightness == Brightness.dark
      ? AppColors.darkMutedForeground
      : const Color(0xFF50627E);
}

