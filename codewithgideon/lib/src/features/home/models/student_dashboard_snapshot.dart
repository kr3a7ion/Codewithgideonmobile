import '../../../core/models/learning_models.dart';
import '../../../core/widgets/course_ring.dart';
import '../../catalog/models/course_model.dart';
import '../../catalog/models/path_model.dart';
import '../../cohorts/models/active_cohort_model.dart';
import '../../cohorts/models/cohort_session_model.dart';
import '../../cohorts/presentation/session_status.dart';
import '../../student/models/student_profile_model.dart';

export '../../../core/widgets/course_ring.dart' show CourseWeekState;

class StudentDashboardSnapshot {
  const StudentDashboardSnapshot({
    required this.profile,
    required this.path,
    required this.course,
    required this.activeCohort,
    required this.unlockedSessions,
    required this.recordedLessons,
    required this.libraryResources,
  });

  final StudentProfileModel profile;
  final PathModel path;
  final CourseModel course;
  final ActiveCohortModel activeCohort;
  final List<CohortSessionModel> unlockedSessions;
  final List<RecordedLesson> recordedLessons;
  final List<CourseResource> libraryResources;

  bool get hasAnyPending =>
      profile.isPending || profile.hasPendingInitialPayment;
  bool get hasPendingTopUp => profile.hasPendingTopUp;
  int get paidWeeks => hasAnyPending ? 0 : profile.weeksToCommit;
  int get totalProgramWeeks => course.durationWeeks;
  int get remainingWeeks =>
      (totalProgramWeeks - paidWeeks).clamp(0, totalProgramWeeks);
  bool get canTopUp =>
      !hasAnyPending &&
      !hasPendingTopUp &&
      profile.status == StudentEnrollmentState.complete &&
      remainingWeeks > 0;
  List<CohortSessionModel> get recordedSessions =>
      unlockedSessions.where((session) => session.hasRecordingUrl).toList()
        ..sort((a, b) => b.startsAt.compareTo(a.startsAt));

  CohortSessionModel? get liveSession {
    if (hasAnyPending) return null;
    final now = DateTime.now();
    for (final session in unlockedSessions) {
      if (isSessionLive(session, now: now)) return session;
    }
    return null;
  }

  CohortSessionModel? get nextSession {
    if (hasAnyPending) return null;
    final now = DateTime.now();
    for (final session in unlockedSessions) {
      if (session.startsAt.isAfter(now)) {
        return session;
      }
    }
    return null;
  }

  CohortSessionModel? get latestRecordedSession {
    if (hasAnyPending || recordedSessions.isEmpty) return null;
    return recordedSessions.firstOrNull;
  }

  /// The week the student is on: the live or next class, else the last paid
  /// week. Null while payment is pending.
  int? get currentWeek {
    if (hasAnyPending || paidWeeks == 0) return null;
    final week = (liveSession ?? nextSession)?.week ?? paidWeeks;
    return week.clamp(1, totalProgramWeeks < 1 ? 1 : totalProgramWeeks);
  }

  /// One entry per course week, for the course ring on Today.
  List<CourseWeekState> get weekStates {
    final current = currentWeek;
    return List.generate(totalProgramWeeks < 1 ? 1 : totalProgramWeeks, (i) {
      final week = i + 1;
      if (week > paidWeeks) return CourseWeekState.locked;
      if (current == null) return CourseWeekState.unlocked;
      if (week < current) return CourseWeekState.done;
      if (week == current) return CourseWeekState.current;
      return CourseWeekState.unlocked;
    });
  }

}

extension<T> on List<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
