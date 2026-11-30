import '../../../core/models/learning_models.dart';
import '../../../core/network/api_client.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../cohorts/data/cohort_repository.dart';
import '../../cohorts/models/active_cohort_model.dart';
import '../../cohorts/models/cohort_session_model.dart';
import '../../resources/data/resource_repository.dart';
import '../../student/data/student_repository.dart';
import '../models/student_dashboard_snapshot.dart';

class DashboardRepository {
  DashboardRepository({
    required ApiClient apiClient,
    required CatalogRepository catalogRepository,
    required CohortRepository cohortRepository,
    required ResourceRepository resourceRepository,
    required StudentRepository studentRepository,
  }) : _apiClient = apiClient,
       _catalogRepository = catalogRepository,
       _cohortRepository = cohortRepository,
       _resourceRepository = resourceRepository,
       _studentRepository = studentRepository;

  final ApiClient _apiClient;
  final CatalogRepository _catalogRepository;
  final CohortRepository _cohortRepository;
  final ResourceRepository _resourceRepository;
  final StudentRepository _studentRepository;

  Future<StudentDashboardSnapshot> fetchDashboard({
    required String uid,
    required String email,
  }) {
    return _apiClient.simulateRequest(() async {
      final profile = await _studentRepository.getStudentProfileByUid(uid);
      if (profile == null) {
        throw StateError(
          'We could not find your student profile yet. Please wait a moment and try again.',
        );
      }
      final path = await _catalogRepository.getPath(
        profile.pathId,
        title: profile.pathTitle,
      );
      final course = await _catalogRepository.getCourseForPath(
        path.id,
        courseId: profile.courseId,
        pathTitle: path.title,
      );
      // The student's own intake comes first; the course's active intake is
      // only a fallback, and a missing one must not break the whole screen.
      ActiveCohortModel activeCohort;
      try {
        activeCohort = await _cohortRepository.getActiveCohortForPath(
          profile.pathId,
        );
      } on StateError {
        activeCohort = ActiveCohortModel(
          pathId: profile.pathId,
          pathTitle: profile.pathTitle,
          cohortId: profile.cohortId ?? '',
          cohortKey: profile.cohortKey ?? profile.cohortId ?? '',
          label: profile.cohortLabel ?? 'Your intake',
          seasonKey: '',
        );
      }
      // Students who haven't paid yet see no classes or resources, so don't
      // query them at all: the security rules only allow these reads for
      // enrolled students, and a rejected query would fail the whole
      // dashboard.
      final isLocked = profile.isPending || profile.hasPendingInitialPayment;
      final unlockedSessions = isLocked
          ? <CohortSessionModel>[]
          : await _cohortRepository.getUnlockedSessions(
              cohortKey:
                  _firstNonEmpty([profile.cohortKey, profile.cohortId]) ??
                  activeCohort.cohortKey,
              pathId: profile.pathId,
              paidWeeks: profile.weeksToCommit,
            );
      final libraryResources = isLocked
          ? <CourseResource>[]
          : await _resourceRepository.getPublishedResourcesForStudent(
              profile: profile,
              resolvedCourseId: course.id,
            );

      // Mirror the source-of-truth session list into a recordings shelf when
      // Firebase has already attached a YouTube or hosted recording URL.
      final recordedLessons =
          unlockedSessions
              .where((session) => session.hasRecordingUrl)
              .map(
                (session) => RecordedLesson(
                  id: session.id,
                  title: session.title,
                  instructor: activeCohort.label,
                  duration: _sessionDurationLabel(session),
                  watched: 'Ready to watch',
                  completed: 0,
                  description: session.notes.isEmpty
                      ? 'Recorded session from your live cohort class.'
                      : session.notes,
                  // Keep lesson attachments explicit so the dashboard only shows
                  // resources that the admin intentionally linked to this class.
                  resources: _resourceRepository.resourcesForSession(
                    resources: libraryResources,
                    session: session,
                    pathId: profile.pathId,
                    courseId: course.id,
                  ),
                ),
              )
              .toList()
            ..sort((a, b) => b.id.compareTo(a.id));

      return StudentDashboardSnapshot(
        profile: profile,
        path: path,
        course: course,
        activeCohort: activeCohort,
        unlockedSessions: unlockedSessions,
        recordedLessons: recordedLessons,
        libraryResources: libraryResources,
      );
    });
  }
}

String _sessionDurationLabel(CohortSessionModel session) {
  final minutes = session.endsAt.difference(session.startsAt).inMinutes;
  if (minutes <= 0) return '60 min';
  if (minutes % 60 == 0) return '${minutes ~/ 60} hr';
  return '$minutes min';
}

String? _firstNonEmpty(List<String?> values) {
  for (final value in values) {
    if (value != null && value.trim().isNotEmpty) return value.trim();
  }
  return null;
}
