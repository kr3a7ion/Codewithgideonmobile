import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:codewithgideon/src/app/router.dart';
import 'package:codewithgideon/src/features/cohorts/data/cohort_repository.dart';
import 'package:codewithgideon/src/features/cohorts/models/class_teaser_model.dart';
import 'package:codewithgideon/src/features/profile/security_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('an update keeps its real time, stored as a number or a timestamp', () {
    final sent = DateTime(2026, 12, 1, 18, 30);
    expect(parseCreatedAt(sent.millisecondsSinceEpoch), sent);
    expect(parseCreatedAt(Timestamp.fromDate(sent)), sent);
  });

  test('the next-class teaser reads the server reply', () {
    final startsAt = DateTime(2027, 1, 6, 19);
    final teaser = ClassTeaser.fromMap({
      'title': 'Layouts',
      'week': 2,
      'startsAtMs': startsAt.millisecondsSinceEpoch,
      'timeTba': false,
    });
    expect(teaser?.title, 'Layouts');
    expect(teaser?.when, 'Week 2 · Wed 6 Jan · 7:00 pm');
    expect(ClassTeaser.fromMap(null), isNull);
  });

  test('unpaid students can open the screen that deletes their account', () {
    expect(pendingEnrollmentAllowedLocation('/security'), isTrue);
    expect(pendingEnrollmentAllowedLocation('/classes'), isFalse);
  });

  testWidgets('deleting needs DELETE typed, and says so when it fails', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deleteAccountProvider.overrideWithValue(() async {
            calls++;
            throw Exception('offline');
          }),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: DeleteAccountSection()),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Delete my account'));
    await tester.pump();
    await tester.tap(find.text('Delete for good'));
    await tester.pump();
    expect(calls, 0);

    await tester.enterText(find.byType(EditableText), 'delete');
    await tester.pump();
    await tester.tap(find.text('Delete for good'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(calls, 1);
    expect(find.textContaining("couldn't delete your account"), findsOneWidget);
  });
}
