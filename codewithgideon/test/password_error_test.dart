import 'package:codewithgideon/src/features/profile/security_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('password errors read like the website', () {
    expect(passwordError('invalid-credential'), contains("isn't right"));
    expect(passwordError('weak-password'), contains('stronger'));
    expect(passwordError('too-many-requests'), contains('Too many'));
    expect(passwordError('requires-recent-login'), contains('sign out'));
    expect(passwordError('anything-else'), contains("couldn't change"));
  });
}
