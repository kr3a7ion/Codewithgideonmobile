import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/network/api_client.dart';
import '../../student/models/student_profile_model.dart';
import '../models/course_model.dart';
import '../models/path_model.dart';

List<CourseSyllabusWeek> _parseSyllabus(dynamic rawSyllabus) {
  final list = rawSyllabus is List ? rawSyllabus : const [];
  return list
      .whereType<Map>()
      .map((item) {
        final data = Map<String, dynamic>.from(
          item.map((key, value) => MapEntry('$key', value)),
        );
        final weekValue = data['week'];
        final title = '${data['title'] ?? ''}'.trim();
        final topicsRaw = item['topics'];
        final topics = topicsRaw is List
            ? topicsRaw
                  .map((topic) => '$topic'.trim())
                  .where((t) => t.isNotEmpty)
                  .toList()
            : <String>[];

        return CourseSyllabusWeek(
          week: weekValue is num
              ? weekValue.toInt()
              : int.tryParse('$weekValue') ?? 1,
          title: title.isNotEmpty ? title : 'Module',
          topics: topics,
        );
      })
      .where((item) => item.title.isNotEmpty || item.topics.isNotEmpty)
      .toList()
    ..sort((a, b) => a.week.compareTo(b.week));
}

class CatalogRepository {
  CatalogRepository({
    required ApiClient apiClient,
    required FirebaseFirestore firebaseFirestore,
  }) : _apiClient = apiClient,
       _firebaseFirestore = firebaseFirestore;

  final ApiClient _apiClient;
  final FirebaseFirestore _firebaseFirestore;

  Future<List<PathModel>> getPaths() {
    return _apiClient.simulateRequest(() async {
      final snapshot = await _firebaseFirestore.collection('paths').get();
      if (snapshot.docs.isEmpty) {
        return <PathModel>[];
      }
      return snapshot.docs.map((doc) {
        final data = doc.data();
        return PathModel(
          id: doc.id,
          title: (data['title'] as String?) ?? 'Untitled Path',
          description: (data['description'] as String?) ?? '',
        );
      }).toList();
    });
  }

  /// The student's path. Older or edited student records can point at a
  /// path id that no longer exists (the web only uses the title), so fall
  /// back to the title, and finally to what the student record says.
  Future<PathModel> getPath(String pathId, {required String title}) {
    return _apiClient.simulateRequest(() async {
      if (pathId.isNotEmpty) {
        final doc = await _firebaseFirestore
            .collection('paths')
            .doc(pathId)
            .get();
        if (doc.exists) return _toPath(doc.id, doc.data()!);
      }
      final all = await _firebaseFirestore.collection('paths').get();
      return pickPath(
        [for (final doc in all.docs) _toPath(doc.id, doc.data())],
        pathId: pathId,
        title: title,
      );
    });
  }

  static PathModel _toPath(String id, Map<String, dynamic> data) => PathModel(
    id: id,
    title: (data['title'] as String?) ?? 'Untitled Path',
    description: (data['description'] as String?) ?? '',
  );

  /// The path whose title matches [title], else one built from the student
  /// record so the screens still load.
  static PathModel pickPath(
    List<PathModel> paths, {
    required String pathId,
    required String title,
  }) {
    final wanted = title.trim().toLowerCase();
    for (final path in paths) {
      if (path.title.trim().toLowerCase() == wanted) return path;
    }
    return PathModel(id: pathId, title: title, description: '');
  }

  /// The student's course, or one built from what the student record saved
  /// when the course document is gone (the website does the same).
  Future<CourseModel> getStudentCourse(
    StudentProfileModel profile, {
    required PathModel path,
  }) async {
    try {
      return await getCourseForPath(
        path.id,
        courseId: profile.courseId,
        pathTitle: path.title,
      );
    } on StateError {
      return courseFromProfile(profile, pathTitle: path.title);
    }
  }

  /// shortcut: price is 0 when the student record has no weeklyRate either;
  /// checkout refuses that, the dashboard just shows the weeks.
  static CourseModel courseFromProfile(
    StudentProfileModel profile, {
    required String pathTitle,
  }) {
    // shortcut: 12 is the standard course length, used when the record has
    // no length saved; a moved or re-saved student gets the real one.
    final saved = profile.courseDurationWeeks > 0
        ? profile.courseDurationWeeks
        : 12;
    final weeks = saved < profile.weeksToCommit ? profile.weeksToCommit : saved;
    return CourseModel(
      id: profile.courseId,
      pathId: profile.pathId,
      title: pathTitle,
      durationWeeks: weeks,
      pricePerWeek: profile.weeklyRate,
      priceLabel: '₦${profile.weeklyRate} / week',
      isActive: true,
      syllabus: const [],
    );
  }

  Future<List<CourseModel>> getCourses() {
    return _apiClient.simulateRequest(() async {
      final snapshot = await _firebaseFirestore.collection('courses').get();
      if (snapshot.docs.isEmpty) {
        return <CourseModel>[];
      }
      return snapshot.docs.map((doc) {
        final data = doc.data();
        return CourseModel(
          id: doc.id,
          pathId: (data['pathId'] as String?) ?? '',
          title: (data['title'] as String?) ?? 'Course',
          durationWeeks: (data['weeks'] as num?)?.toInt() ?? 4,
          pricePerWeek: (data['pricePerWeek'] as num?)?.toInt() ?? 10000,
          priceLabel: (data['priceLabel'] as String?) ?? 'N10,000 / week',
          isActive: (data['isActive'] as bool?) ?? true,
          syllabus: _parseSyllabus(data['syllabus']),
        );
      }).toList();
    });
  }

  Future<CourseModel> getCourseForPath(
    String pathId, {
    String? courseId,
    String? pathTitle,
  }) {
    return _apiClient.simulateRequest(() async {
      final courses = await getCourses();
      if (courseId != null) {
        final exactMatch = courses.where((course) => course.id == courseId);
        if (exactMatch.isNotEmpty) {
          return exactMatch.first;
        }
      }
      final matches = courses.where(
        (course) => course.pathId == pathId && course.isActive,
      );
      if (matches.isNotEmpty) return matches.first;
      final title = pathTitle?.trim().toLowerCase() ?? '';
      final byTitle = courses.where(
        (course) =>
            course.isActive && course.title.trim().toLowerCase() == title,
      );
      if (title.isNotEmpty && byTitle.isNotEmpty) return byTitle.first;
      throw StateError('This course is not available right now.');
    });
  }
}
