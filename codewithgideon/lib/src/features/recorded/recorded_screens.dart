import '../classes/learn_screen.dart' show openResources;
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:youtube_player_flutter/youtube_player_flutter.dart';

import '../../core/models/learning_models.dart';
import '../../core/services/playback_security_service.dart';
import '../../core/state/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_controls.dart';
import '../../core/widgets/app_scaffold.dart';
import '../../core/widgets/states/app_state_widgets.dart';
import '../cohorts/models/cohort_session_model.dart';
import '../cohorts/presentation/session_status.dart';
import '../resources/open_resource.dart';
import 'data/watch_progress_repository.dart';

class RecordedPlayerScreen extends ConsumerWidget {
  const RecordedPlayerScreen({super.key, required this.lessonId});

  final String lessonId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashboardState = ref.watch(dashboardSnapshotProvider);

    return dashboardState.when(
      loading: () => const AppScreen(
        body: SafeArea(
          top: false,
          child: AppLoadingState(
            compact: true,
            title: 'Loading recording...',
            message: 'Preparing your in-app playback experience.',
          ),
        ),
      ),
      error: (error, _) => AppScreen(
        body: SafeArea(
          top: false,
          child: AppErrorState(
            compact: true,
            title: 'Recording unavailable',
            message: 'We could not load this recorded session right now.',
            onRetry: () => ref.refresh(dashboardSnapshotProvider),
          ),
        ),
      ),
      data: (dashboard) {
        CohortSessionModel? session;
        for (final item in dashboard.unlockedSessions) {
          if (item.id == lessonId && item.hasRecordingUrl) {
            session = item;
            break;
          }
        }
        final matchingLessons = dashboard.recordedLessons
            .where((item) => item.id == lessonId)
            .toList();
        final relatedLesson = matchingLessons.isEmpty
            ? null
            : matchingLessons.first;

        if (session == null) {
          return const AppScreen(
            body: SafeArea(
              top: false,
              child: AppEmptyState(
                title: 'Recording not ready',
                message:
                    'This class does not have a published recording link yet.',
                icon: Icons.play_lesson_outlined,
              ),
            ),
          );
        }

        return AppScreen(
          body: _ProtectedRecordedPlayer(
            session: session,
            relatedResources: relatedLesson?.resources ?? const [],
          ),
        );
      },
    );
  }
}

class _ProtectedRecordedPlayer extends ConsumerStatefulWidget {
  const _ProtectedRecordedPlayer({
    required this.session,
    required this.relatedResources,
  });

  final CohortSessionModel session;
  final List<CourseResource> relatedResources;

  @override
  ConsumerState<_ProtectedRecordedPlayer> createState() =>
      _ProtectedRecordedPlayerState();
}

class _ProtectedRecordedPlayerState
    extends ConsumerState<_ProtectedRecordedPlayer> {
  static const _saveEvery = Duration(seconds: 10);

  YoutubePlayerController? _controller;
  bool _isLoading = true;
  bool _isPlayable = true;
  bool _isFullscreen = false;
  bool _didEnableSecurePlayback = false;
  // Keeps the same player (and its web view) when it moves between the
  // page and full screen, so the video doesn't reload.
  final _playerKey = GlobalKey();

  // Watch progress, shared with the website.
  WatchProgressRepository? _progressRepository;
  String? _uid;
  WatchProgress? _savedAtOpen;
  bool _resumed = false;
  bool _completed = false;
  int _position = 0;
  int _duration = 0;
  int _lastSavedPosition = -1;
  DateTime _lastSavedAt = DateTime.fromMillisecondsSinceEpoch(0);
  PlayerState _lastPlayerState = PlayerState.unknown;
  bool _disposing = false;

  /// True once the saved progress has loaded (or failed to), so resuming
  /// waits for it instead of starting from 0.
  bool _progressLoaded = false;

  /// After "Mark as not watched", don't let the 90% rule mark it watched
  /// again until playback has gone back below that point.
  bool _holdAutoComplete = false;

  @override
  void initState() {
    super.initState();
    _enableSecurePlayback();
    // Kept here because ref can't be used once the screen is disposed, and the
    // last position is saved then.
    _progressRepository = ref.read(watchProgressRepositoryProvider);
    _uid = ref.read(authControllerProvider).session?.uid;

    final recordingUri = Uri.tryParse(widget.session.recordingUrl);
    final videoId = recordingUri == null
        ? null
        : youtubeIdOf(recordingUri);
    if (videoId != null) {
      _controller = YoutubePlayerController(
        initialVideoId: videoId,
        flags: const YoutubePlayerFlags(
          autoPlay: true,
          mute: false,
          loop: false,
          disableDragSeek: true,
          enableCaption: false,
          forceHD: false,
          hideControls: true,
          controlsVisibleAtStart: false,
          hideThumbnail: true,
          showLiveFullscreenButton: false,
        ),
      )..addListener(_onPlayerStateChange);
    } else {
      _isPlayable = false;
      _isLoading = false;
    }
  }

  Future<void> _enableSecurePlayback() async {
    await PlaybackSecurityService.enableSecurePlayback();
    if (mounted) {
      _didEnableSecurePlayback = true;
    }
  }

  void _onPlayerStateChange() {
    final controller = _controller;
    if (controller == null) return;
    if (controller.value.isReady && _isLoading) {
      setState(() => _isLoading = false);
    }

    final playerState = controller.value.playerState;
    final position = controller.value.position.inSeconds;
    final duration = controller.metadata.duration.inSeconds;
    if (duration > 0) _duration = duration;
    if (position > 0) _position = position;
    if (_holdAutoComplete &&
        _duration > 0 &&
        _position / _duration < watchedAt) {
      _holdAutoComplete = false;
    }

    _resumeOnce(controller);

    final stateChanged = playerState != _lastPlayerState;
    _lastPlayerState = playerState;
    if (playerState == PlayerState.playing) {
      if (DateTime.now().difference(_lastSavedAt) >= _saveEvery) {
        _saveProgress();
      }
    } else if (stateChanged &&
        (playerState == PlayerState.paused ||
            playerState == PlayerState.ended)) {
      _saveProgress(completed: playerState == PlayerState.ended ? true : null);
    }
  }

  /// Picks up where the student stopped last time, unless they had nearly
  /// finished or already watched it.
  void _resumeOnce(YoutubePlayerController controller) {
    if (_resumed || !controller.value.isReady || !_progressLoaded) return;
    _resumed = true;
    // Hold off the first automatic save so it can't record 0 s before the
    // jump back to the saved spot has happened.
    _lastSavedAt = DateTime.now();
    final saved = _savedAtOpen;
    if (saved == null || saved.completed) return;
    final nearEnd = saved.duration > 0 && saved.position >= saved.duration - 15;
    if (saved.position > 15 && !nearEnd) {
      controller.seekTo(Duration(seconds: saved.position));
    }
  }

  void _saveProgress({bool? completed}) {
    final uid = _uid;
    final repository = _progressRepository;
    if (uid == null || repository == null) return;
    // Before resuming, the player may still be at 0 s; an automatic save then
    // would wipe the saved position.
    if (completed == null && !_resumed) return;
    final reachedEnd =
        !_holdAutoComplete &&
        _duration > 0 &&
        _position / _duration >= watchedAt;
    final isCompleted = completed ?? (_completed || reachedEnd);
    if (_position == _lastSavedPosition && isCompleted == _completed) return;
    _lastSavedAt = DateTime.now();
    _lastSavedPosition = _position;
    if (isCompleted != _completed && mounted && !_disposing) {
      setState(() => _completed = isCompleted);
    } else {
      _completed = isCompleted;
    }
    repository
        .save(
          uid: uid,
          sessionId: widget.session.id,
          position: _position,
          duration: _duration,
          completed: isCompleted,
        )
        .catchError((Object _) {
          // Offline or not allowed: the student can keep watching.
        });
  }

  /// Full screen is ours, not the package's: its builder watched every
  /// screen-size change and, on one that arrived before the turn, left full
  /// screen and forced portrait again, so the video never stayed sideways.
  void _setFullscreen(bool on) {
    SystemChrome.setPreferredOrientations(
      on
          ? const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
          : const [DeviceOrientation.portraitUp],
    );
    setState(() => _isFullscreen = on);
  }

  void _toggleWatched() {
    final watched = !_completed;
    if (!watched) {
      // Start the recording over, so its position doesn't count as watched
      // again on the next save.
      _position = 0;
      _holdAutoComplete = true;
      _controller?.seekTo(Duration.zero);
    }
    if (watched && _duration > 0) _position = _duration;
    _saveProgress(completed: watched);
    showAppSnackBar(
      context,
      watched ? 'Marked as watched.' : 'Marked as not watched.',
    );
  }

  @override
  void dispose() {
    _disposing = true;
    final controller = _controller;
    if (controller != null) {
      final position = controller.value.position.inSeconds;
      if (position > 0) _position = position;
      _saveProgress();
      controller.removeListener(_onPlayerStateChange);
      controller.dispose();
    }
    if (_didEnableSecurePlayback) {
      PlaybackSecurityService.disableSecurePlayback();
    }
    if (_isFullscreen) {
      SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final status = resolveSessionStatus(widget.session);
    final controller = _controller;
    // Saved progress can arrive after the screen opens; use it until the
    // player has had its chance to resume.
    final progressState = ref.watch(watchProgressProvider);
    final progressReady = progressState.hasValue || progressState.hasError;
    final saved = progressState.maybeWhen(
      data: (items) => items[widget.session.id],
      orElse: () => null,
    );
    if (saved != null && _savedAtOpen == null && !_resumed) {
      _savedAtOpen = saved;
      _completed = saved.completed;
      _position = saved.position;
      _duration = saved.duration;
    }
    if (progressReady && !_progressLoaded) {
      _progressLoaded = true;
      // The player may already be ready and waiting; resume after this frame.
      if (controller != null && controller.value.isReady) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _resumeOnce(controller);
        });
      }
    }
    final watchedFraction = _completed
        ? 1.0
        : _duration > 0
        ? (_position / _duration).clamp(0.0, 1.0)
        : 0.0;

    final player = controller == null
        ? null
        : KeyedSubtree(
            key: _playerKey,
            child: YoutubePlayer(
              controller: controller,
              // Our overlay draws the design's bar and times.
              showVideoProgressIndicator: false,
              onReady: () {
                if (mounted) {
                  setState(() => _isLoading = false);
                }
              },
            ),
          );

    return PopScope(
      // Back leaves full screen first, then the page.
      canPop: !_isFullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isFullscreen) _setFullscreen(false);
      },
      child: _RecordedPlayerLayout(
        session: widget.session,
        relatedResources: widget.relatedResources,
        status: status,
        isDark: isDark,
        isPlayable: _isPlayable,
        isLoading: _isLoading,
        player: player,
        isFullscreen: _isFullscreen,
        onToggleFullscreen: () => _setFullscreen(!_isFullscreen),
        controller: controller,
        isWatched: _completed,
        watchedFraction: watchedFraction,
        durationSeconds: _duration,
        onToggleWatched: _toggleWatched,
      ),
    );
  }
}

/// Dark player area on top, a light sheet below with the class details, and
/// an "Ask about this moment" bar that carries the current playback time.
class _RecordedPlayerLayout extends StatefulWidget {
  const _RecordedPlayerLayout({
    required this.session,
    required this.relatedResources,
    required this.status,
    required this.isDark,
    required this.isPlayable,
    required this.isLoading,
    required this.player,
    required this.controller,
    required this.isWatched,
    required this.watchedFraction,
    required this.durationSeconds,
    required this.onToggleWatched,
    required this.onToggleFullscreen,
    this.isFullscreen = false,
  });

  final CohortSessionModel session;
  final List<CourseResource> relatedResources;
  final SessionStatusSnapshot status;
  final bool isDark;
  final bool isPlayable;
  final bool isLoading;
  final Widget? player;
  final YoutubePlayerController? controller;
  final bool isFullscreen;
  final bool isWatched;
  final double watchedFraction;
  final int durationSeconds;
  final VoidCallback onToggleWatched;
  final VoidCallback onToggleFullscreen;

  @override
  State<_RecordedPlayerLayout> createState() => _RecordedPlayerLayoutState();
}

class _RecordedPlayerLayoutState extends State<_RecordedPlayerLayout> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final session = widget.session;
    final controller = widget.controller;

    final playerArea = AspectRatio(
      aspectRatio: 16 / 9,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: AppColors.deepBlue),
          if (widget.player != null)
            widget.player!
          else
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  widget.isPlayable
                      ? 'Preparing playback...'
                      : 'This recording is not in a supported YouTube format yet.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: Colors.white70,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          if (widget.player != null && !widget.isLoading && controller != null)
            Positioned.fill(
              child: _SecurePlayerOverlay(
                controller: controller,
                isFullscreen: widget.isFullscreen,
                onToggleFullscreen: widget.onToggleFullscreen,
              ),
            ),
          if (widget.isLoading)
            Container(
              color: AppColors.deepBlue,
              alignment: Alignment.center,
              child: Text(
                'W${session.week}',
                style: theme.textTheme.displayLarge?.copyWith(
                  color: Colors.white.withValues(alpha: 0.08),
                ),
              ),
            ),
        ],
      ),
    );

    if (widget.isFullscreen) {
      return ColoredBox(
        color: Colors.black,
        child: Center(child: playerArea),
      );
    }

    final notes = session.notes.trim();
    final resources = widget.relatedResources;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: ColoredBox(
      color: AppColors.deepBlue,
      child: Column(
        children: [
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
              child: Row(
                children: [
                  Semantics(
                    button: true,
                    label: 'Back',
                    child: InkWell(
                      onTap: () => context.pop(),
                      customBorder: const CircleBorder(),
                      child: CircleAvatar(
                        radius: 20,
                        backgroundColor: Colors.white.withValues(alpha: 0.14),
                        child: const Icon(
                          Icons.arrow_back_rounded,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          playerArea,
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: theme.scaffoldBackgroundColor,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(28),
                ),
              ),
              child: Column(
                children: [
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
                      children: [
                        Center(
                          child: Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(
                              color: _sheetLine(context),
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                        const Gap(16),
                        Text(
                          'WEEK ${session.week} · RECORDING',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: AppColors.teal,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.2,
                          ),
                        ),
                        const Gap(6),
                        Text(
                          session.title,
                          style: theme.textTheme.displaySmall?.copyWith(
                            fontSize: 30,
                          ),
                        ),
                        const Gap(14),
                        _WatchProgressRow(
                          isWatched: widget.isWatched,
                          fraction: widget.watchedFraction,
                          recordedLabel: _recordedLabel(
                            session,
                            widget.durationSeconds,
                          ),
                          onToggle: widget.onToggleWatched,
                        ),
                        const Gap(16),
                        _SheetTabs(
                          labels: [
                            'Notes',
                            resources.isEmpty
                                ? 'Resources'
                                : 'Resources · ${resources.length}',
                            'Ask',
                          ],
                          value: _tab,
                          onChanged: (index) => setState(() => _tab = index),
                        ),
                        const Gap(16),
                        if (_tab == 0)
                          Text(
                            notes.isEmpty
                                ? 'Class notes will appear here when Gideon adds them.'
                                : notes,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              height: 1.6,
                            ),
                          )
                        else if (_tab == 1) ...[
                          for (final resource in resources) ...[
                            AppCard(
                              radius: 18,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 4,
                              ),
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  _resourceIcon(resource.type),
                                  color: AppColors.teal,
                                ),
                                title: Text(
                                  resource.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                trailing: const Icon(
                                  Icons.open_in_new_rounded,
                                  size: 18,
                                ),
                                onTap: () =>
                                    openCourseResource(context, resource),
                              ),
                            ),
                            const Gap(10),
                          ],
                          if (resources.isEmpty)
                            Text(
                              'No files for this class yet.',
                              style: theme.textTheme.bodyMedium,
                            ),
                          TextButton(
                            onPressed: () => openResources(context),
                            style: TextButton.styleFrom(
                              foregroundColor: AppColors.teal,
                            ),
                            child: const Text('Browse all resources'),
                          ),
                        ] else ...[
                          Text(
                            'Stuck on part of this class? Ask Gideon. Use the bar below to send the exact moment you are watching.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              height: 1.55,
                            ),
                          ),
                          const Gap(14),
                          AppButton(
                            label: 'Open chat with Gideon',
                            onPressed: () =>
                                context.push('/mentor/${session.id}'),
                          ),
                        ],
                      ],
                    ),
                  ),
                  _AskAboutMoment(session: session, controller: controller),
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

class _SheetTabs extends StatelessWidget {
  const _SheetTabs({
    required this.labels,
    required this.value,
    required this.onChanged,
  });

  final List<String> labels;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkMuted : AppColors.muted,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: Semantics(
                button: true,
                selected: i == value,
                child: GestureDetector(
                  onTap: () => onChanged(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: i == value
                          ? Theme.of(context).cardColor
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      labels[i],
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        fontWeight: i == value
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: i == value
                            ? (isDark
                                  ? AppColors.darkForeground
                                  : AppColors.foreground)
                            : (isDark
                                  ? AppColors.darkMutedForeground
                                  : AppColors.mutedForeground),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Opens the chat with the current playback time already typed in.
class _AskAboutMoment extends StatelessWidget {
  const _AskAboutMoment({required this.session, required this.controller});

  final CohortSessionModel session;
  final YoutubePlayerController? controller;

  @override
  Widget build(BuildContext context) {
    final controller = this.controller;
    final theme = Theme.of(context);

    Widget bar(Duration position) {
      final seconds = position.inSeconds;
      return SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Semantics(
          button: true,
          label: seconds > 0
              ? 'Ask Gideon about ${_formatPlaybackClock(position)}'
              : 'Ask Gideon about this class',
          excludeSemantics: true,
          child: InkWell(
            onTap: () => context.push(
              seconds > 0
                  ? '/mentor/${session.id}?at=$seconds'
                  : '/mentor/${session.id}',
            ),
            borderRadius: BorderRadius.circular(999),
            child: Container(
              padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
              decoration: BoxDecoration(
                color: theme.cardColor,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: _sheetLine(context)),
                boxShadow: AppShadows.card,
              ),
              child: Row(
                children: [
                  if (seconds > 0) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.orange.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.schedule_rounded,
                            size: 15,
                            color: AppColors.orange,
                          ),
                          const Gap(4),
                          Text(
                            _formatPlaybackClock(position),
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: AppColors.orange,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Gap(10),
                  ] else
                    const Gap(10),
                  Expanded(
                    child: Text(
                      seconds > 0
                          ? 'Ask about this moment'
                          : 'Ask Gideon about this class',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: _sheetMuted(context),
                      ),
                    ),
                  ),
                  const CircleAvatar(
                    radius: 22,
                    backgroundColor: AppColors.teal,
                    child: Icon(Icons.send_rounded, color: Colors.white),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    if (controller == null) return bar(Duration.zero);
    return ValueListenableBuilder<YoutubePlayerValue>(
      valueListenable: controller,
      builder: (context, value, _) => bar(value.position),
    );
  }
}

String _recordedLabel(CohortSessionModel session, int durationSeconds) {
  final date = DateFormat('d MMM').format(session.startsAt);
  if (durationSeconds <= 0) return 'Recorded $date';
  final minutes = (durationSeconds / 60).round();
  final length = minutes >= 60
      ? '${minutes ~/ 60} h ${(minutes % 60).toString().padLeft(2, '0')}'
      : '$minutes min';
  return 'Recorded $date · $length';
}

Color _sheetLine(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? AppColors.darkBorder
    : const Color(0xFFC9D3E1);

Color _sheetMuted(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? AppColors.darkMutedForeground
    : AppColors.mutedForeground;

/// A small ring with the percent, the date, and a Watched toggle.
class _WatchProgressRow extends StatelessWidget {
  const _WatchProgressRow({
    required this.isWatched,
    required this.fraction,
    required this.recordedLabel,
    required this.onToggle,
  });

  final bool isWatched;
  final double fraction;
  final String recordedLabel;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final percent = isWatched ? 100 : (fraction * 100).round();
    return Row(
      children: [
        SizedBox.square(
          dimension: 38,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CircularProgressIndicator(
                value: isWatched ? 1 : fraction,
                strokeWidth: 3,
                color: AppColors.teal,
                backgroundColor: _sheetLine(context),
              ),
              Text(
                '$percent',
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: AppColors.teal,
                ),
              ),
            ],
          ),
        ),
        const Gap(12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isWatched
                    ? 'Watched'
                    : percent > 0
                    ? '$percent% watched'
                    : 'Not started',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                recordedLabel,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: _sheetMuted(context),
                ),
              ),
            ],
          ),
        ),
        Semantics(
          button: true,
          toggled: isWatched,
          label: isWatched ? 'Watched. Tap to undo' : 'Mark as watched',
          excludeSemantics: true,
          child: InkWell(
            onTap: onToggle,
            borderRadius: BorderRadius.circular(999),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: isWatched ? AppColors.teal : Colors.transparent,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: isWatched ? AppColors.teal : _sheetLine(context),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.check_rounded,
                    size: 16,
                    color: isWatched ? Colors.white : AppColors.teal,
                  ),
                  const Gap(6),
                  Text(
                    'Watched',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: isWatched ? Colors.white : AppColors.teal,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SecurePlayerOverlay extends StatefulWidget {
  const _SecurePlayerOverlay({
    required this.controller,
    required this.isFullscreen,
    required this.onToggleFullscreen,
  });

  final YoutubePlayerController controller;
  final bool isFullscreen;
  final VoidCallback onToggleFullscreen;

  @override
  State<_SecurePlayerOverlay> createState() => _SecurePlayerOverlayState();
}

class _SecurePlayerOverlayState extends State<_SecurePlayerOverlay> {
  Timer? _hideTimer;
  bool _controlsVisible = true;
  // Where the thumb is while the student drags it, before the seek.
  double? _dragSeconds;

  @override
  void initState() {
    super.initState();
    _scheduleHide();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      setState(() => _controlsVisible = false);
    });
  }

  void _showControls() {
    if (!_controlsVisible) {
      setState(() => _controlsVisible = true);
    }
    _scheduleHide();
  }

  void _toggleControls() {
    if (_controlsVisible) {
      _hideTimer?.cancel();
      setState(() => _controlsVisible = false);
      return;
    }
    _showControls();
  }

  void _toggleFullscreen() {
    widget.onToggleFullscreen();
    _showControls();
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.center,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: _toggleControls,
        child: ValueListenableBuilder<YoutubePlayerValue>(
          valueListenable: widget.controller,
          builder: (context, value, _) {
            final duration = value.metaData.duration;
            final durationLabel = _formatPlaybackClock(duration);
            final positionLabel = _formatPlaybackClock(value.position);
            final canTogglePlayback = value.isReady && !value.hasError;

            return Stack(
              fit: StackFit.expand,
              children: [
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 180),
                  opacity: _controlsVisible ? 1 : 0,
                  child: IgnorePointer(
                    ignoring: !_controlsVisible,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Colors.black.withValues(alpha: 0.08),
                            Colors.transparent,
                            Colors.black.withValues(alpha: 0.34),
                          ],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                      ),
                    ),
                  ),
                ),
                // Design: a big white play button in the middle, ±10s
                // beside it, the orange bar and times along the bottom.
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 180),
                  opacity: _controlsVisible ? 1 : 0,
                  child: IgnorePointer(
                    ignoring: !_controlsVisible,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _SecurePlayerControlButton(
                                icon: Icons.replay_10_rounded,
                                tooltip: 'Back 10 seconds',
                                onTap: !canTogglePlayback
                                    ? null
                                    : () {
                                        _seekBy(
                                          widget.controller,
                                          value.position,
                                          -10,
                                        );
                                        _showControls();
                                      },
                              ),
                              const Gap(22),
                              Semantics(
                                button: true,
                                label: value.isPlaying ? 'Pause' : 'Play',
                                child: InkWell(
                                  onTap: !canTogglePlayback
                                      ? null
                                      : () {
                                          if (value.isPlaying) {
                                            widget.controller.pause();
                                          } else {
                                            widget.controller.play();
                                          }
                                          _showControls();
                                        },
                                  customBorder: const CircleBorder(),
                                  child: Container(
                                    width: 64,
                                    height: 64,
                                    decoration: const BoxDecoration(
                                      color: Colors.white,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      value.isPlaying
                                          ? Icons.pause_rounded
                                          : Icons.play_arrow_rounded,
                                      color: AppColors.deepBlue,
                                      size: 34,
                                    ),
                                  ),
                                ),
                              ),
                              const Gap(22),
                              _SecurePlayerControlButton(
                                icon: Icons.forward_10_rounded,
                                tooltip: 'Forward 10 seconds',
                                onTap: !canTogglePlayback
                                    ? null
                                    : () {
                                        _seekBy(
                                          widget.controller,
                                          value.position,
                                          10,
                                        );
                                        _showControls();
                                      },
                              ),
                            ],
                          ),
                        ),
                        Positioned(
                          top: 8,
                          right: 8,
                          child: _SecurePlayerControlButton(
                            icon: widget.isFullscreen
                                ? Icons.fullscreen_exit_rounded
                                : Icons.fullscreen_rounded,
                            tooltip: widget.isFullscreen
                                ? 'Exit full screen'
                                : 'Full screen',
                            onTap: value.isReady ? _toggleFullscreen : null,
                          ),
                        ),
                        Positioned(
                          left: 16,
                          right: 16,
                          bottom: 6,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  trackHeight: 4,
                                  activeTrackColor: AppColors.orange,
                                  inactiveTrackColor: Colors.white.withValues(
                                    alpha: 0.28,
                                  ),
                                  thumbColor: Colors.white,
                                  overlayShape: SliderComponentShape.noOverlay,
                                  thumbShape: const RoundSliderThumbShape(
                                    enabledThumbRadius: 7,
                                  ),
                                  trackShape:
                                      const RectangularSliderTrackShape(),
                                ),
                                child: Slider(
                                  value: duration.inSeconds == 0
                                      ? 0
                                      : (_dragSeconds ??
                                                value.position.inSeconds
                                                    .toDouble())
                                            .clamp(
                                              0,
                                              duration.inSeconds.toDouble(),
                                            ),
                                  max: duration.inSeconds == 0
                                      ? 1
                                      : duration.inSeconds.toDouble(),
                                  semanticFormatterCallback: (_) =>
                                      '$positionLabel of $durationLabel',
                                  onChanged: !canTogglePlayback ||
                                          duration.inSeconds == 0
                                      ? null
                                      : (next) {
                                          setState(() => _dragSeconds = next);
                                          _showControls();
                                        },
                                  onChangeEnd: (next) {
                                    widget.controller.seekTo(
                                      Duration(seconds: next.round()),
                                      allowSeekAhead: true,
                                    );
                                    setState(() => _dragSeconds = null);
                                  },
                                ),
                              ),
                              const Gap(6),
                              Row(
                                children: [
                                  Text(
                                    positionLabel,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    durationLabel,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: AppColors.tealLight,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SecurePlayerControlButton extends StatelessWidget {
  const _SecurePlayerControlButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.14),
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Icon(icon, color: Colors.white, size: 22),
        ),
      ),
    );
  }
}

void _seekBy(
  YoutubePlayerController controller,
  Duration currentPosition,
  int deltaSeconds,
) {
  final nextPosition = currentPosition + Duration(seconds: deltaSeconds);
  controller.seekTo(
    nextPosition.isNegative ? Duration.zero : nextPosition,
    allowSeekAhead: true,
  );
}

String _formatPlaybackClock(Duration value) {
  final safeValue = value.isNegative ? Duration.zero : value;
  final hours = safeValue.inHours;
  final minutes = safeValue.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = safeValue.inSeconds.remainder(60).toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:$minutes:$seconds';
  }
  return '${safeValue.inMinutes}:$seconds';
}

/// The YouTube video id in a watch, youtu.be or embed link, else null.
String? youtubeIdOf(Uri uri) {
  final host = uri.host.toLowerCase();
  if (host.contains('youtu.be')) {
    return uri.pathSegments.isEmpty ? null : uri.pathSegments.first;
  }
  if (host.contains('youtube.com')) {
    final videoId = uri.queryParameters['v'];
    if (videoId != null && videoId.isNotEmpty) return videoId;
    final embedIndex = uri.pathSegments.indexOf('embed');
    if (embedIndex != -1 && embedIndex + 1 < uri.pathSegments.length) {
      return uri.pathSegments[embedIndex + 1];
    }
  }
  return null;
}

IconData _resourceIcon(String type) {
  switch (type.toLowerCase()) {
    case 'video':
      return Icons.ondemand_video_rounded;
    case 'code':
      return Icons.code_rounded;
    case 'link':
      return Icons.link_rounded;
    default:
      return Icons.description_outlined;
  }
}



/// A YouTube video added as a course resource, played in the same locked
/// player as recordings so the student never lands on YouTube.
class ResourceVideoScreen extends StatefulWidget {
  const ResourceVideoScreen({super.key, required this.videoId, required this.title});

  final String videoId;
  final String title;

  @override
  State<ResourceVideoScreen> createState() => _ResourceVideoScreenState();
}

class _ResourceVideoScreenState extends State<ResourceVideoScreen> {
  late final YoutubePlayerController _controller = YoutubePlayerController(
    initialVideoId: widget.videoId,
    flags: const YoutubePlayerFlags(
      autoPlay: true,
      hideControls: true,
      controlsVisibleAtStart: false,
      enableCaption: false,
      hideThumbnail: true,
      disableDragSeek: true,
    ),
  );
  final _playerKey = GlobalKey();
  bool _ready = false;
  bool _fullscreen = false;

  @override
  void initState() {
    super.initState();
    PlaybackSecurityService.enableSecurePlayback();
  }

  void _setFullscreen(bool on) {
    SystemChrome.setPreferredOrientations(
      on
          ? const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
          : const [DeviceOrientation.portraitUp],
    );
    setState(() => _fullscreen = on);
  }

  @override
  void dispose() {
    if (_fullscreen) {
      SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    }
    PlaybackSecurityService.disableSecurePlayback();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = AspectRatio(
      aspectRatio: 16 / 9,
      child: Stack(
        fit: StackFit.expand,
        children: [
          KeyedSubtree(
            key: _playerKey,
            child: YoutubePlayer(
              controller: _controller,
              showVideoProgressIndicator: false,
              onReady: () => setState(() => _ready = true),
            ),
          ),
          if (_ready)
            Positioned.fill(
              child: _SecurePlayerOverlay(
                controller: _controller,
                isFullscreen: _fullscreen,
                onToggleFullscreen: () => _setFullscreen(!_fullscreen),
              ),
            ),
        ],
      ),
    );
    return PopScope(
      canPop: !_fullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _fullscreen) _setFullscreen(false);
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: ColoredBox(
          color: _fullscreen ? Colors.black : AppColors.deepBlue,
          child: _fullscreen
              ? Center(child: player)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
                      child: Semantics(
                        button: true,
                        label: 'Back',
                        child: InkWell(
                          onTap: () => context.pop(),
                          customBorder: const CircleBorder(),
                          child: CircleAvatar(
                            radius: 20,
                            backgroundColor: Colors.white.withValues(alpha: 0.14),
                            child: const Icon(
                              Icons.arrow_back_rounded,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                    player,
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                      child: Text(
                        widget.title,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
