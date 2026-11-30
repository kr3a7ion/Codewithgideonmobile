import 'package:codewithgideon/src/features/catalog/data/catalog_repository.dart';
import 'package:codewithgideon/src/features/catalog/models/path_model.dart';
import 'package:codewithgideon/src/features/student/models/student_profile_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const paths = [
    PathModel(id: 'web', title: 'Frontend Web', description: ''),
    PathModel(id: 'flutter2', title: 'Flutter & Mobile', description: ''),
  ];

  test('a stale path id falls back to the matching title', () {
    final path = CatalogRepository.pickPath(
      paths,
      pathId: 'flutter-old',
      title: ' flutter & mobile ',
    );
    expect(path.id, 'flutter2');
  });

  test('no match still gives a path from the student record', () {
    final path = CatalogRepository.pickPath(
      paths,
      pathId: 'gone',
      title: 'Data Science',
    );
    expect(path.id, 'gone');
    expect(path.title, 'Data Science');
  });

  test('a missing course is rebuilt from the student record', () {
    final course = CatalogRepository.courseFromProfile(
      StudentProfileModel(
        uid: 'u',
        fullName: 'A',
        email: '',
        phone: '',
        ageRange: '',
        gender: '',
        pathTitle: 'Flutter',
        pathId: 'p',
        courseId: 'gone',
        weeksToCommit: 3,
        status: StudentEnrollmentState.complete,
        joinedAt: DateTime(2026),
        courseDurationWeeks: 12,
        weeklyRate: 10000,
      ),
      pathTitle: 'Flutter',
    );
    expect(course.durationWeeks, 12);
    expect(course.pricePerWeek, 10000);
    expect(course.id, 'gone');
  });

  test('with no saved length the ring still shows a full course', () {
    final course = CatalogRepository.courseFromProfile(
      StudentProfileModel(
        uid: 'u',
        fullName: 'A',
        email: '',
        phone: '',
        ageRange: '',
        gender: '',
        pathTitle: 'Flutter',
        pathId: 'p',
        courseId: 'gone',
        weeksToCommit: 2,
        status: StudentEnrollmentState.complete,
        joinedAt: DateTime(2026),
      ),
      pathTitle: 'Flutter',
    );
    expect(course.durationWeeks, 12);
  });
}
