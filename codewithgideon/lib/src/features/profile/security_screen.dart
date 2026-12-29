import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_controls.dart';
import '../../core/widgets/app_scaffold.dart';
import '../entry/state/auth_provider.dart';

/// How the student signs in, password change, and account deletion, the
/// same as the website's "Sign-in and security" card.
class SecurityScreen extends StatefulWidget {
  const SecurityScreen({super.key});

  @override
  State<SecurityScreen> createState() => _SecurityScreenState();
}

class _SecurityScreenState extends State<SecurityScreen> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _repeat = TextEditingController();
  bool _open = false;
  bool _busy = false;
  ({bool ok, String text})? _message;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _repeat.dispose();
    super.dispose();
  }

  Future<void> _change(User user) async {
    setState(() => _message = null);
    if (_next.text.length < 8) {
      setState(
        () => _message = (
          ok: false,
          text: 'Your new password needs at least 8 characters.',
        ),
      );
      return;
    }
    if (_next.text != _repeat.text) {
      setState(
        () => _message = (
          ok: false,
          text: "The two new passwords don't match.",
        ),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await user.reauthenticateWithCredential(
        EmailAuthProvider.credential(
          email: user.email!,
          password: _current.text,
        ),
      );
      await user.updatePassword(_next.text);
      _current.clear();
      _next.clear();
      _repeat.clear();
      if (!mounted) return;
      setState(() {
        _open = false;
        _message = (ok: true, text: 'Password changed.');
      });
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      setState(() => _message = (ok: false, text: passwordError(error.code)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reset(User user) async {
    setState(() => _message = null);
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: user.email!);
      if (!mounted) return;
      setState(
        () => _message = (
          ok: true,
          text: 'We sent a reset link to ${user.email}.',
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _message = (
          ok: false,
          text: "We couldn't send the email. Please try again.",
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final user = FirebaseAuth.instance.currentUser;
    final providers = [
      for (final info in user?.providerData ?? const <UserInfo>[])
        info.providerId,
    ];
    final google = providers.contains('google.com');
    final password = providers.contains('password') || providers.isEmpty;
    final verified = user?.emailVerified ?? false;

    return AppScreen(
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Semantics(
                button: true,
                label: 'Back',
                child: InkWell(
                  onTap: () => context.pop(),
                  customBorder: const CircleBorder(),
                  child: CircleAvatar(
                    radius: 22,
                    backgroundColor: theme.cardColor,
                    child: Icon(
                      Icons.arrow_back_rounded,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
              ),
            ),
            const Gap(18),
            Text('Sign-in and security', style: theme.textTheme.displaySmall),
            const Gap(18),
            AppCard(
              radius: 24,
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Line(
                    icon: Icons.key_rounded,
                    color: AppColors.teal,
                    text: google && password
                        ? 'You sign in with Google or your email and password'
                        : google
                        ? 'You sign in with Google'
                        : 'You sign in with your email and password',
                  ),
                  const Gap(10),
                  _Line(
                    icon: verified
                        ? Icons.verified_outlined
                        : Icons.gpp_maybe_outlined,
                    color: verified ? AppColors.teal : AppColors.orange,
                    text: verified ? 'Email verified' : 'Email not verified yet',
                  ),
                  if (_message case final message?) ...[
                    const Gap(14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: (message.ok ? AppColors.teal : AppColors.danger)
                            .withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        message.text,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: message.ok
                              ? AppColors.tealDark
                              : AppColors.danger,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                  if (password && user?.email != null) ...[
                    const Gap(16),
                    if (_open) ...[
                      AppTextField(
                        label: 'Current password',
                        hint: 'Your current password',
                        controller: _current,
                        obscureText: true,
                      ),
                      const Gap(12),
                      AppTextField(
                        label: 'New password',
                        hint: 'At least 8 characters',
                        controller: _next,
                        obscureText: true,
                      ),
                      const Gap(12),
                      AppTextField(
                        label: 'Repeat new password',
                        hint: 'Type it again',
                        controller: _repeat,
                        obscureText: true,
                      ),
                      const Gap(16),
                      AppButton(
                        label: 'Change password',
                        isLoading: _busy,
                        onPressed: _busy ? null : () => _change(user!),
                      ),
                      const Gap(8),
                      Row(
                        children: [
                          TextButton(
                            onPressed: () => setState(() => _open = false),
                            child: const Text('Cancel'),
                          ),
                          const Spacer(),
                          Flexible(
                            child: TextButton(
                              onPressed: () => _reset(user!),
                              style: TextButton.styleFrom(
                                foregroundColor: AppColors.teal,
                              ),
                              child: const Text('Email me a reset link'),
                            ),
                          ),
                        ],
                      ),
                    ] else
                      AppButton(
                        label: 'Change password',
                        variant: AppButtonVariant.outline,
                        onPressed: () => setState(() => _open = true),
                      ),
                  ],
                ],
              ),
            ),
            const Gap(18),
            const DeleteAccountSection(),
          ],
        ),
      ),
    );
  }
}

/// Deletes the account on the server. A provider so tests can replace it.
final deleteAccountProvider = Provider<Future<void> Function()>((ref) {
  return () => ref
      .read(firebaseFunctionsProvider)
      .httpsCallable('deleteMyAccount')
      .call<void>({'confirm': 'DELETE'});
});

/// "Delete my account": the student types DELETE, then it's gone for good.
class DeleteAccountSection extends ConsumerStatefulWidget {
  const DeleteAccountSection({super.key});

  @override
  ConsumerState<DeleteAccountSection> createState() =>
      _DeleteAccountSectionState();
}

class _DeleteAccountSectionState extends ConsumerState<DeleteAccountSection> {
  final _typed = TextEditingController();
  bool _open = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    // Read first: the screen may be gone by the time the server answers.
    final auth = ref.read(authControllerProvider.notifier);
    final router = GoRouter.maybeOf(context);
    try {
      await ref.read(deleteAccountProvider)();
      await auth.logout();
      router?.go('/welcome');
    } catch (error) {
      if (!mounted) return;
      final message = error is FirebaseFunctionsException
          ? error.message ?? ''
          : '';
      setState(() {
        _busy = false;
        // The server's own words are sentences; Firebase's are codes.
        _error = message.contains(' ')
            ? message
            : "We couldn't delete your account. Check your connection and try again.";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!_open) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => setState(() => _open = true),
          style: TextButton.styleFrom(foregroundColor: AppColors.danger),
          child: const Text('Delete my account'),
        ),
      );
    }
    final confirmed = _typed.text.trim().toUpperCase() == 'DELETE';
    return AppCard(
      radius: 24,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Delete your account?', style: theme.textTheme.titleLarge),
          const Gap(8),
          Text(
            "This can't be undone. Your profile, watch progress, badges, chat and screenshots are deleted, and you lose any weeks you've paid for. If you want a refund, ask Gideon first. We keep your payment records for accounting.",
            style: theme.textTheme.bodyMedium,
          ),
          const Gap(16),
          AppTextField(
            label: 'Type DELETE to confirm',
            hint: 'DELETE',
            controller: _typed,
            onChanged: (_) => setState(() {}),
          ),
          if (_error case final error?) ...[
            const Gap(12),
            Text(
              error,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppColors.danger,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const Gap(16),
          Opacity(
            opacity: confirmed ? 1 : 0.5,
            child: AppButton(
              label: 'Delete for good',
              variant: AppButtonVariant.danger,
              isLoading: _busy,
              onPressed: confirmed && !_busy ? _delete : null,
            ),
          ),
          const Gap(8),
          TextButton(
            onPressed: _busy
                ? null
                : () => setState(() {
                    _open = false;
                    _error = null;
                    _typed.clear();
                  }),
            child: const Text('Keep my account'),
          ),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.color, required this.text});

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const Gap(10),
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
        ),
      ],
    );
  }
}

/// Plain words for Firebase's password errors, the same as the website.
String passwordError(String code) {
  if (code.contains('wrong-password') || code.contains('invalid-credential')) {
    return "Your current password isn't right.";
  }
  if (code.contains('weak-password')) {
    return 'Choose a stronger password (at least 8 characters).';
  }
  if (code.contains('too-many-requests')) {
    return 'Too many tries. Wait a few minutes and try again.';
  }
  if (code.contains('requires-recent-login')) {
    return 'For safety, sign out and back in, then change your password.';
  }
  return "We couldn't change your password. Please try again.";
}
