// Renders every designed screen to PNG for a side-by-side check with Figma.
// Not part of `flutter test`. Run: flutter test --update-goldens preview_test
import 'dart:async';
import 'dart:io';

import 'package:codewithgideon/src/core/models/learning_models.dart';
import 'package:codewithgideon/src/core/theme/app_theme.dart';
import 'package:codewithgideon/src/core/widgets/bottom_nav.dart';
import 'package:codewithgideon/src/features/catalog/data/catalog_repository.dart';
import 'package:codewithgideon/src/features/catalog/models/course_model.dart';
import 'package:codewithgideon/src/features/catalog/models/path_model.dart';
import 'package:codewithgideon/src/features/classes/class_screens.dart';
import 'package:codewithgideon/src/features/classes/learn_screen.dart';
import 'package:codewithgideon/src/features/cohorts/models/active_cohort_model.dart';
import 'package:codewithgideon/src/features/cohorts/models/cohort_message_model.dart';
import 'package:codewithgideon/src/features/cohorts/models/cohort_session_model.dart';
import 'package:codewithgideon/src/features/community/community_screens.dart';
import 'package:codewithgideon/src/features/community/models/community_space_model.dart';
import 'package:codewithgideon/src/features/community/models/mentor_request_model.dart';
import 'package:codewithgideon/src/features/community/state/community_notifications_provider.dart';
import 'package:codewithgideon/src/features/community/state/community_spaces_provider.dart';
import 'package:codewithgideon/src/features/community/state/mentor_request_provider.dart';
import 'package:codewithgideon/src/features/entry/data/auth_repository.dart';
import 'package:codewithgideon/src/features/entry/entry_screens.dart';
import 'package:codewithgideon/src/features/entry/state/auth_provider.dart';
import 'package:codewithgideon/src/features/home/dashboard_screen.dart';
import 'package:codewithgideon/src/features/home/models/student_dashboard_snapshot.dart';
import 'package:codewithgideon/src/features/home/state/dashboard_provider.dart';
import 'package:codewithgideon/src/features/payment/data/payment_repository.dart';
import 'package:codewithgideon/src/features/payment/models/payment_checkout_model.dart';
import 'package:codewithgideon/src/features/payment/payment_screen.dart';
import 'package:codewithgideon/src/features/payment/state/payment_provider.dart';
import 'package:codewithgideon/src/features/profile/profile_screens.dart';
import 'package:codewithgideon/src/features/profile/security_screen.dart';
import 'package:codewithgideon/src/features/recorded/data/watch_progress_repository.dart';
import 'package:codewithgideon/src/features/recorded/recorded_screens.dart';
import 'package:codewithgideon/src/features/student/data/student_repository.dart';
import 'package:codewithgideon/src/features/student/models/student_profile_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

final now = DateTime.now();

CohortSessionModel session(
  int week,
  String title,
  DateTime start, {
  bool recording = false,
  String notes = '',
}) {
  return CohortSessionModel(
    id: 's$week',
    cohortKey: 'FLUTTER-2026-09',
    week: week,
    pathId: 'flutter',
    pathTitle: 'Flutter & Mobile App Development',
    title: title,
    startsAt: start,
    endsAt: start.add(const Duration(hours: 1, minutes: 30)),
    joinUrl: 'https://meet.example.com/x',
    recordingUrl: recording ? 'https://youtu.be/dQw4w9WgXcQ' : '',
    notes: notes,
    isPublished: true,
  );
}

final profile = StudentProfileModel(
  uid: 'u1',
  fullName: 'Ada Lovelace',
  email: 'ada@example.com',
  phone: '08030000000',
  ageRange: '18-24',
  gender: 'Female',
  pathTitle: 'Flutter & Mobile App Development',
  pathId: 'flutter',
  courseId: 'c1',
  weeksToCommit: 5,
  status: StudentEnrollmentState.complete,
  joinedAt: DateTime(2026, 9, 1),
  cohortId: 'FLUTTER',
  cohortLabel: 'September intake',
  cohortKey: 'FLUTTER-2026-09',
);

const course = CourseModel(
  id: 'c1',
  pathId: 'flutter',
  title: 'Flutter & Mobile App Development',
  durationWeeks: 12,
  pricePerWeek: 10000,
  priceLabel: '₦10,000 a week',
  isActive: true,
  syllabus: [],
);

StudentDashboardSnapshot snapshot({bool live = true}) {
  return StudentDashboardSnapshot(
    profile: profile,
    path: const PathModel(
      id: 'flutter',
      title: 'Flutter & Mobile App Development',
      description: '',
    ),
    course: course,
    activeCohort: const ActiveCohortModel(
      pathId: 'flutter',
      pathTitle: 'Flutter & Mobile App Development',
      cohortId: 'FLUTTER',
      cohortKey: 'FLUTTER-2026-09',
      label: 'September intake',
      seasonKey: '2026-09',
    ),
    unlockedSessions: [
      session(1, 'Dart basics', now.subtract(const Duration(days: 15)),
          recording: true),
      session(2, 'Flexbox in practice', now.subtract(const Duration(days: 8)),
          recording: true,
          notes:
              'We moved app state into providers and read it with ref.watch.'),
      live
          ? session(3, 'State management with Riverpod',
              now.subtract(const Duration(minutes: 20)))
          : session(3, 'State management with Riverpod',
              now.subtract(const Duration(days: 1)), recording: true),
      session(4, 'Navigation and routing',
          now.add(const Duration(days: 2, hours: 4, minutes: 18)),
          notes:
              'Finish the counter exercise from week 3 and install go_router in your starter project.'),
      session(5, 'Firebase Auth', now.add(const Duration(days: 9))),
    ],
    recordedLessons: const <RecordedLesson>[],
    libraryResources: const [
      CourseResource(
        name: 'Starter project · GitHub',
        type: 'link',
        size: '',
        url: 'https://github.com/x/y',
        sessionId: 's4',
      ),
      CourseResource(
        name: 'Riverpod cheat sheet',
        type: 'pdf',
        size: '1 MB',
        url: 'https://example.com/a.pdf',
        sessionId: 's2',
      ),
    ],
  );
}

class FakeAuth extends AuthController {
  FakeAuth(super.ref, AuthState initial) {
    state = initial;
  }
}

class FakeMentor extends MentorConversationNotifier {
  FakeMentor(super.query, this.items);
  final List<MentorChatMessage> items;
  @override
  Future<List<MentorChatMessage>> build() async => items;
}

class FakePayments implements PaymentRepository {
  @override
  Future<PaymentCheckoutModel> loadCheckout({
    required String uid,
    required PaymentFlowKind kind,
  }) async {
    return PaymentCheckoutModel(
      kind: kind,
      profile: StudentProfileModel(
        uid: 'u1',
        fullName: 'Ada Lovelace',
        email: 'ada@example.com',
        phone: '',
        ageRange: '18-24',
        gender: '',
        pathTitle: course.title,
        pathId: 'flutter',
        courseId: 'c1',
        weeksToCommit: 4,
        status: StudentEnrollmentState.pending,
        joinedAt: DateTime(2026, 9, 1),
        cohortLabel: 'September intake · starts Tue 4 Nov',
      ),
      course: course,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeStudents implements StudentRepository {
  @override
  Future<StudentProfileModel?> getStudentProfileByUid(String uid) async =>
      null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeCatalog implements CatalogRepository {
  @override
  Future<List<PathModel>> getPaths() async => const [
    PathModel(id: 'flutter', title: 'Flutter', description: ''),
  ];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MentorChatMessage msg(String id, String body, bool mine, Duration ago) {
  return MentorChatMessage(
    id: id,
    conversationId: 'c',
    sessionId: 'general',
    body: body,
    senderType: mine ? MentorChatSenderType.user : MentorChatSenderType.admin,
    senderName: mine ? 'Ada' : 'Gideon',
    createdAt: now.subtract(ago),
  );
}

final chat = [
  msg('m1', 'At 31:40: My cards overflow on small phones. What am I missing?',
      true, const Duration(hours: 3)),
  msg('m2',
      'Wrap each card in `Expanded`, or switch to a `Wrap` widget so it flows onto the next line.',
      false, const Duration(minutes: 10)),
  msg('m3', 'Wrap did it. Thank you!', true, const Duration(minutes: 5)),
];

/// The app's tab shell: light teal wash, floating tab bar.
Widget shell(Widget body, int tab) {
  return Builder(
    builder: (context) => Scaffold(
      extendBody: true,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0, 0.45],
            colors: [
              Color.alphaBlend(
                AppColors.teal.withValues(alpha: 0.10),
                AppColors.background,
              ),
              AppColors.background,
            ],
          ),
        ),
        child: body,
      ),
      bottomNavigationBar: PremiumBottomNav(currentIndex: tab, onTap: (_) {}),
    ),
  );
}

Future<void> loadFont(String family, String path) async {
  final file = File(path);
  if (!file.existsSync()) return;
  final loader = FontLoader(family)
    ..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
  await loader.load();
}

void main() {
  setUpAll(() async {
    // Real network here so google_fonts loads the same fonts the app uses.
    HttpOverrides.global = null;
    final tmp = Directory.systemTemp.createTempSync('fonts').path;
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => tmp,
        );
    for (final w in [300, 400, 500, 600, 700, 800]) {
      final weight = FontWeight.values[w ~/ 100 - 1];
      GoogleFonts.manrope(fontWeight: weight);
      GoogleFonts.sora(fontWeight: weight);
    }
    await GoogleFonts.pendingFonts();
    await loadFont('Roboto', 'preview_test/fonts/Manrope.ttf');
    final root = Platform.environment['FLUTTER_ROOT'] ?? '';
    await loadFont(
      'MaterialIcons',
      '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
  });

  Future<void> render(
    WidgetTester tester,
    String name,
    Widget screen, {
    StudentDashboardSnapshot? data,
    bool loading = false,
    List<MentorChatMessage> messages = const [],
    bool signedIn = true,
    Future<void> Function(WidgetTester)? act,
    double height = 844,
  }) async {
    SharedPreferences.setMockInitialValues({});
    debugDisableShadows = false;
    addTearDown(() => debugDisableShadows = true);
    tester.view.physicalSize = Size(390 * 2, height * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final dash = data ?? snapshot();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWith(
            (ref) => Completer<AuthRepository>().future,
          ),
          authControllerProvider.overrideWith(
            (ref) => FakeAuth(
              ref,
              signedIn
                  ? const AuthState(
                      status: AuthStatus.authenticated,
                      session: AuthSession(
                        uid: 'u1',
                        email: 'ada@example.com',
                        accessToken: '',
                        enrollmentStatus: EnrollmentStatus.enrolled,
                        isEmailVerified: true,
                      ),
                    )
                  : const AuthState(status: AuthStatus.unauthenticated),
            ),
          ),
          dashboardSnapshotProvider.overrideWithValue(
            loading ? const AsyncLoading() : AsyncData(dash),
          ),
          dashboardNotificationsProvider.overrideWith((ref) async {}),
          unreadMessagesCountProvider.overrideWith((ref) async => 2),
          mentorConversationProvider.overrideWith(
            () => FakeMentor(const MentorConversationQuery(), messages),
          ),
          cohortMessagesProvider.overrideWith(
            (ref) => Stream.value([
              CohortMessageModel(
                id: 'u1',
                cohortId: 'FLUTTER',
                cohortLabel: 'September intake',
                title: 'Class moved',
                body: "Thursday's class moves to 8 pm. Same link.",
                ctaLabel: '',
                ctaUrl: '',
                sentBy: 'admin',
                createdAt: now.subtract(const Duration(hours: 2)),
              ),
            ]),
          ),
          communitySpacesProvider.overrideWith(
            (ref) => Stream.value(const [
              CommunitySpaceModel(
                id: 'room1',
                title: 'September intake',
                description: 'Your cohort group on WhatsApp.',
                isPublished: true,
                sortOrder: 1,
                cohortLabel: 'Flutter · 18 students',
                roomUrl: 'https://chat.whatsapp.com/x',
                category: 'whatsapp',
              ),
            ]),
          ),
          watchProgressProvider.overrideWith(
            (ref) => Stream.value(const {
              's2': WatchProgress(
                sessionId: 's2',
                position: 1900,
                duration: 5400,
                completed: false,
              ),
            }),
          ),
          paymentRepositoryProvider.overrideWithValue(FakePayments()),
          studentRepositoryProvider.overrideWithValue(FakeStudents()),
          catalogRepositoryProvider.overrideWithValue(FakeCatalog()),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          home: screen,
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    if (act != null) {
      await act(tester);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('out/$name.png'),
    );
  }

  testWidgets('01 today live', (t) async {
    await render(t, '01-today-live', shell(const DashboardScreen(), 0),
        messages: chat, height: 1800);
  });
  testWidgets('02 today next', (t) async {
    await render(t, '02-today-next', shell(const DashboardScreen(), 0),
        data: snapshot(live: false), messages: chat, height: 1364);
  });
  testWidgets('04 learn', (t) async {
    await render(t, '04-learn', shell(const LearnScreen(), 1), height: 961);
  });
  testWidgets('05 chat', (t) async {
    await render(t, '05-chat', shell(const ChatScreen(), 2), messages: chat, height: 894);
  });
  testWidgets('06 me', (t) async {
    await render(t, '06-me', shell(const ProfileScreen(), 3), height: 1098);
  });
  testWidgets('07 welcome', (t) async {
    await render(t, '07-welcome', const WelcomeScreen(), signedIn: false);
  });
  testWidgets('08 sign in', (t) async {
    await render(t, '08-sign-in', const LoginScreen(), signedIn: false);
  });
  testWidgets('09 sign up details', (t) async {
    await render(t, '09-signup-details', const ContinueRegistrationScreen());
  });
  testWidgets('10 weeks', (t) async {
    await render(
      t,
      '10-weeks',
      const PaymentScreen(kind: PaymentFlowKind.initial),
    );
  });
  testWidgets('11 review', (t) async {
    await render(
      t,
      '11-review',
      const PaymentScreen(kind: PaymentFlowKind.initial),
      act: (t) async {
        await t.tap(find.text('Continue'));
      },
    );
  });
  testWidgets('14 class before start', (t) async {
    await render(t, '14-class-before', const ClassDetailsScreen(classId: 's4'));
  });
  testWidgets('15 room', (t) async {
    await render(t, '15-room', const ClassChatScreen(channelId: 'room1'));
  });
  testWidgets('16 chat empty', (t) async {
    await render(t, '16-chat-empty', shell(const ChatScreen(), 2));
  });
  testWidgets('18 updates', (t) async {
    await render(t, '18-updates', const DirectMessagesScreen(), messages: chat);
  });
  testWidgets('19 resources', (t) async {
    await render(t, '19-resources', shell(const LearnScreen(), 1),
        act: (t) async => t.tap(find.text('Resources').first));
  });
  testWidgets('18 updates', (t) async {
    await render(t, '18-updates', const DirectMessagesScreen(), messages: chat);
  });
  testWidgets('19 resources', (t) async {
    await render(t, '19-resources', shell(const LearnScreen(), 1),
        act: (t) async => t.tap(find.text('Resources').first));
  });
  testWidgets('20 mentor page', (t) async {
    await render(t, '20-mentor', const AskMentorScreen(sessionId: null, contextType: MentorRequestContext.recorded), messages: chat);
  });
  testWidgets('03 recording', (t) async {
    await render(t, '03-recording', const RecordedPlayerScreen(lessonId: 's2'), height: 919);
  });
  testWidgets('30 verify', (t) async {
    await render(t, '30-verify', const VerifyEmailScreen());
  });
  testWidgets('31 forgot', (t) async {
    await render(t, '31-forgot', const ForgotPasswordScreen());
  });
  testWidgets('32 settings', (t) async {
    await render(t, '32-settings', const SettingsScreen());
  });
  testWidgets('33 edit-profile', (t) async {
    await render(t, '33-edit-profile', const EditProfileScreen());
  });
  testWidgets('34 privacy', (t) async {
    await render(t, '34-privacy', const PrivacyPolicyScreen());
  });
  testWidgets('35 gate', (t) async {
    await render(t, '35-gate', const EnrollmentGateScreen());
  });
  testWidgets('36 security', (t) async {
    await render(t, '36-security', const SecurityScreen());
  });
  testWidgets('37 badges', (t) async {
    await render(t, '37-badges', const CertificatesScreen());
  });
  testWidgets('38 onboarding', (t) async {
    await render(t, '38-onboarding', const OnboardingScreen());
  });
  testWidgets('17 loading', (t) async {
    await render(t, '17-loading', shell(const DashboardScreen(), 0),
        loading: true);
  });
}
