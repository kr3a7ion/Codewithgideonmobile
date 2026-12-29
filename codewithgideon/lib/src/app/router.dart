import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/state/app_providers.dart';
import '../core/widgets/app_scaffold.dart';
// ...existing code...
import '../features/classes/class_screens.dart';
import '../features/classes/learn_screen.dart';
import '../features/community/community_screens.dart';
import '../features/community/models/mentor_request_model.dart';
import '../features/entry/entry_screens.dart';
import '../features/home/dashboard_screen.dart';
import '../features/payment/models/payment_checkout_model.dart';
import '../features/payment/payment_screen.dart';
import '../features/profile/profile_screens.dart';
import '../features/profile/security_screen.dart';
import '../features/recorded/recorded_screens.dart';

final _rootNavigatorKey = GlobalKey<NavigatorState>();
GlobalKey<NavigatorState> get appRootNavigatorKey => _rootNavigatorKey;
final _dashboardNavigatorKey = GlobalKey<NavigatorState>(
  debugLabel: 'dashboard',
);
final _classesNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'classes');
final _communityNavigatorKey = GlobalKey<NavigatorState>(
  debugLabel: 'community',
);
final _profileNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'profile');

final appRouterProvider = Provider<GoRouter>((ref) {
  // Built once. A change in sign-in or onboarding only re-runs redirect, so
  // the open screens (and an error on the login form) survive it.
  final refresh = ValueNotifier<int>(0);
  ref.listen(authControllerProvider, (_, _) => refresh.value++);
  ref.listen(hasSeenOnboardingProvider, (_, _) => refresh.value++);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: '/',
    refreshListenable: refresh,
    redirect: (context, state) {
      final authState = ref.read(authControllerProvider);
      final onboardingState = ref.read(hasSeenOnboardingProvider);
      final hasSeenOnboarding = onboardingState.maybeWhen(
        data: (value) => value,
        orElse: () => false,
      );
      final location = state.matchedLocation;
      final isBooting =
          authState.status == AuthStatus.booting || onboardingState.isLoading;
      final isProtected = const [
        '/dashboard',
        '/classes',
        '/community',
        '/profile',
        '/mentor',
        '/recorded',
        '/video',
        '/ai-tutor',
        '/payment',
        '/certificates',
        '/settings',
      ].any(location.startsWith);
      final isPaymentRoute = location.startsWith('/payment');
      final isTopUpPaymentRoute =
          isPaymentRoute && state.uri.queryParameters['mode'] == 'topup';
      final isAuthFlow = const [
        '/welcome',
        '/login',
        '/signup',
        '/forgot-password',
        '/continue-registration',
      ].contains(location);
      final isVerificationRoute = location == '/verify-email';
      final isLegalRoute = location == '/privacy';

      if (isBooting) {
        return location == '/' ? null : '/';
      }

      if (location == '/') {
        if (!hasSeenOnboarding) return '/onboarding';
        if (!authState.isAuthenticated) return '/welcome';
        return _signedInHome(authState);
      }

      if (!hasSeenOnboarding && location != '/onboarding') {
        return '/onboarding';
      }

      if (hasSeenOnboarding && location == '/onboarding') {
        if (!authState.isAuthenticated) return '/welcome';
        return _signedInHome(authState);
      }

      if (!authState.isAuthenticated) {
        if (isProtected ||
            location == '/enrollment' ||
            location == '/continue-registration' ||
            isVerificationRoute) {
          return '/welcome';
        }
        return null;
      }

      if (authState.requiresEmailVerification) {
        return isVerificationRoute ? null : '/verify-email';
      }

      if (isVerificationRoute) {
        return _signedInHome(authState);
      }

      if (authState.enrollmentStatus == EnrollmentStatus.notRegistered &&
          location != '/continue-registration' &&
          !isLegalRoute) {
        return '/continue-registration';
      }

      if (authState.enrollmentStatus == EnrollmentStatus.pending) {
        if (isTopUpPaymentRoute) return _initialPaymentLocation();
        if (isPaymentRoute ||
            location == '/continue-registration' ||
            isLegalRoute ||
            pendingEnrollmentAllowedLocation(location)) {
          return null;
        }
        return '/dashboard';
      }

      if (isAuthFlow && location != '/continue-registration') {
        if (authState.enrollmentStatus == EnrollmentStatus.notRegistered) {
          return '/continue-registration';
        }
        if (authState.enrollmentStatus == EnrollmentStatus.enrolled) {
          return '/dashboard';
        }
        return '/dashboard';
      }

      if (authState.enrollmentStatus != EnrollmentStatus.enrolled &&
          isProtected &&
          !isPaymentRoute) {
        return '/enrollment';
      }

      if (location == '/enrollment' &&
          authState.enrollmentStatus == EnrollmentStatus.enrolled) {
        return '/dashboard';
      }

      return null;
    },
    routes: [
      GoRoute(path: '/', builder: (context, state) => const SplashScreen()),
      GoRoute(
        path: '/onboarding',
        builder: (context, state) => const OnboardingScreen(),
      ),
      GoRoute(
        path: '/welcome',
        builder: (context, state) => const WelcomeScreen(),
      ),
      GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
      GoRoute(
        path: '/signup',
        builder: (context, state) => const SignUpScreen(),
      ),
      GoRoute(
        path: '/forgot-password',
        builder: (context, state) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: '/verify-email',
        builder: (context, state) => const VerifyEmailScreen(),
      ),
      GoRoute(
        path: '/continue-registration',
        builder: (context, state) => const ContinueRegistrationScreen(),
      ),
      GoRoute(
        path: '/enrollment',
        builder: (context, state) => const EnrollmentGateScreen(),
      ),
      GoRoute(
        path: '/payment',
        builder: (context, state) {
          final mode = state.uri.queryParameters['mode'];
          final rawReturnTo = state.uri.queryParameters['returnTo'];
          final returnTo = rawReturnTo != null && rawReturnTo.startsWith('/')
              ? rawReturnTo
              : null;
          return PaymentScreen(
            kind: mode == 'topup'
                ? PaymentFlowKind.topUp
                : PaymentFlowKind.initial,
            returnTo: returnTo,
          );
        },
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return MainNavigationShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            navigatorKey: _dashboardNavigatorKey,
            routes: [
              GoRoute(
                path: '/dashboard',
                builder: (context, state) => const DashboardScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: _classesNavigatorKey,
            routes: [
              GoRoute(
                path: '/classes',
                builder: (context, state) => const LearnScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: _communityNavigatorKey,
            routes: [
              GoRoute(
                path: '/community',
                builder: (context, state) => const ChatScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: _profileNavigatorKey,
            routes: [
              GoRoute(
                path: '/profile',
                builder: (context, state) => const ProfileScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/classes/:id',
        builder: (context, state) =>
            ClassDetailsScreen(classId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/video',
        builder: (context, state) {
          final extra = state.extra as Map<String, String>? ?? const {};
          return ResourceVideoScreen(
            videoId: extra['id'] ?? '',
            title: extra['title'] ?? '',
          );
        },
      ),
      GoRoute(
        path: '/recorded/:id',
        builder: (context, state) =>
            RecordedPlayerScreen(lessonId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/mentor',
        builder: (context, state) => const AskMentorScreen(
          sessionId: null,
          contextType: MentorRequestContext.recorded,
        ),
      ),
      GoRoute(
        path: '/mentor/:sessionId',
        builder: (context, state) => AskMentorScreen(
          sessionId: state.pathParameters['sessionId']!,
          contextType: MentorRequestContext.recorded,
          initialText: momentPrefix(state.uri.queryParameters['at']),
        ),
      ),
      GoRoute(
        path: '/ai-tutor/:lessonId',
        builder: (context, state) {
          final source = state.uri.queryParameters['source'];
          return AskMentorScreen(
            sessionId: state.pathParameters['lessonId']!,
            contextType: source == 'live'
                ? MentorRequestContext.live
                : MentorRequestContext.recorded,
          );
        },
      ),
      // ...existing code...
      GoRoute(
        path: '/community/chat/:channelId',
        builder: (context, state) =>
            ClassChatScreen(channelId: state.pathParameters['channelId']!),
      ),
      GoRoute(
        path: '/community/messages',
        builder: (context, state) => const DirectMessagesScreen(),
      ),
      GoRoute(
        path: '/certificates',
        builder: (context, state) => const CertificatesScreen(),
      ),
      GoRoute(
        path: '/profile/edit',
        builder: (context, state) => const EditProfileScreen(),
      ),
      GoRoute(
        path: '/settings',
        builder: (context, state) => const SettingsScreen(),
      ),
      GoRoute(
        path: '/security',
        builder: (context, state) => const SecurityScreen(),
      ),
      GoRoute(
        path: '/privacy',
        builder: (context, state) => const PrivacyPolicyScreen(),
      ),
    ],
  );
});

String _signedInHome(AuthState authState) {
  if (authState.requiresEmailVerification) {
    return '/verify-email';
  }
  if (authState.enrollmentStatus == EnrollmentStatus.notRegistered) {
    return '/continue-registration';
  }
  if (authState.enrollmentStatus == EnrollmentStatus.pending) {
    return '/dashboard';
  }
  if (authState.enrollmentStatus == EnrollmentStatus.enrolled) {
    return '/dashboard';
  }
  return '/enrollment';
}

String _initialPaymentLocation() {
  return '/payment?mode=initial&returnTo=%2Fcontinue-registration';
}

bool pendingEnrollmentAllowedLocation(String location) {
  // Security too: that's where they delete their account.
  return const ['/dashboard', '/profile', '/security'].contains(location);
}

/// "At 31:40: " for a question about a moment in a recording, so Gideon sees
/// the time in the message itself. Empty when there is no valid time.
String momentPrefix(String? seconds) {
  final total = int.tryParse(seconds ?? '');
  if (total == null || total <= 0) return '';
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = (total % 60).toString().padLeft(2, '0');
  final clock = h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
  return 'At $clock: ';
}
