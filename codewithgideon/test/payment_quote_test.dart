import 'package:codewithgideon/src/features/catalog/models/course_model.dart';
import 'package:codewithgideon/src/features/payment/models/payment_checkout_model.dart';
import 'package:codewithgideon/src/features/student/models/pending_payment_model.dart';
import 'package:codewithgideon/src/features/student/models/student_profile_model.dart';
import 'package:flutter_test/flutter_test.dart';

PaymentCheckoutModel _checkout({
  PaymentFlowKind kind = PaymentFlowKind.initial,
  int weeksToCommit = 0,
  StudentEnrollmentState status = StudentEnrollmentState.pending,
  PendingPaymentModel? pending,
}) {
  return PaymentCheckoutModel(
    kind: kind,
    profile: StudentProfileModel(
      uid: 'u1',
      fullName: 'Ada Student',
      email: 'ada@example.com',
      phone: '08030000000',
      ageRange: '18-24',
      gender: 'Female',
      pathTitle: 'Flutter',
      pathId: 'flutter',
      courseId: 'course_flutter',
      weeksToCommit: weeksToCommit,
      status: status,
      joinedAt: DateTime(2026, 11, 1),
      pendingPayment: pending,
    ),
    course: const CourseModel(
      id: 'course_flutter',
      pathId: 'flutter',
      title: 'Flutter',
      durationWeeks: 12,
      pricePerWeek: 10000,
      priceLabel: '₦10,000 a week',
      isActive: true,
      syllabus: [],
    ),
  );
}

void main() {
  test('first payment: price is weeks x weekly rate, up to the course', () {
    final checkout = _checkout();
    expect(checkout.suggestedWeeks, 4);
    expect(checkout.quote(4).totalPrice, 40000);
    expect(checkout.quote(4).totalPriceKobo, 4000000);
    expect(checkout.quote(20).weeks, 12);
    expect(checkout.quote(0).weeks, 1);
  });

  test('top-up: only the weeks left can be bought', () {
    final checkout = _checkout(
      kind: PaymentFlowKind.topUp,
      weeksToCommit: 9,
      status: StudentEnrollmentState.complete,
    );
    expect(checkout.maxAllowedWeeks, 3);
    expect(checkout.suggestedWeeks, 1);
    expect(checkout.quote(5).weeks, 3);
    expect(checkout.quote(5).totalPrice, 30000);
  });

  test('top-up on a fully paid course costs nothing and offers nothing', () {
    final checkout = _checkout(
      kind: PaymentFlowKind.topUp,
      weeksToCommit: 12,
      status: StudentEnrollmentState.complete,
    );
    expect(checkout.maxAllowedWeeks, 0);
    expect(checkout.quote(1).weeks, 0);
    expect(checkout.quote(1).totalPrice, 0);
  });

  test('a waiting checkout keeps the weeks the student chose', () {
    final checkout = _checkout(
      pending: const PendingPaymentModel(
        kind: PendingPaymentKind.initial,
        weeks: 6,
        amount: 60000,
        reference: 'CWG_X',
        isPending: true,
      ),
    );
    expect(checkout.suggestedWeeks, 6);
  });
}
