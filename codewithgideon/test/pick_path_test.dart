import 'package:codewithgideon/src/features/catalog/data/catalog_repository.dart';
import 'package:codewithgideon/src/features/catalog/models/path_model.dart';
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
}
