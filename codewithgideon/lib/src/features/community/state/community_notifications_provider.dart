import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../cohorts/models/cohort_message_model.dart';
import '../models/mentor_request_model.dart';
import 'mentor_request_provider.dart';
import '../../home/state/dashboard_provider.dart';
import '../../../core/state/settings_provider.dart';
import '../../../core/services/notification_service.dart';

// Streams emit several times in a row (cache, then server). These are
// checked before any await, so one message is announced once per run.
final _announcedReplyIds = <String>{};
int _announcedUpdatesAt = 0;

const String readNotificationIdsKey = 'community.readNotificationIds';
const String hiddenNotificationIdsKey = 'community.hiddenNotificationIds';
const String readMentorReplyIdsKey = 'mentor.readReplyIds';
const String hiddenMentorReplyIdsKey = 'mentor.hiddenReplyIds';

/// The signed-in student, or null. A variable so tests can switch students.
String? Function() currentPrefsUid = () =>
    Firebase.apps.isEmpty ? null : FirebaseAuth.instance.currentUser?.uid;

// Each student keeps their own markers, so a shared phone doesn't show one
// student's updates as read to the next.
String _scoped(String key) {
  final uid = currentPrefsUid();
  return uid == null ? key : '$key.$uid';
}

Future<Set<String>> _readIds(SharedPreferences prefs, String key) async {
  final scoped = _scoped(key);
  final ids = prefs.getStringList(scoped);
  if (ids != null || scoped == key) return ids?.toSet() ?? <String>{};

  // Markers from before they were per student go to whoever is signed in.
  final old = prefs.getStringList(key);
  if (old == null) return <String>{};
  await prefs.setStringList(scoped, old);
  await prefs.remove(key);
  return old.toSet();
}

Future<void> _writeIds(SharedPreferences prefs, String key, Set<String> ids) =>
    prefs.setStringList(_scoped(key), ids.toList());

Future<Set<String>> loadReadNotificationIds() async {
  final prefs = await SharedPreferences.getInstance();
  return _readIds(prefs, readNotificationIdsKey);
}

Future<Set<String>> loadHiddenNotificationIds() async {
  final prefs = await SharedPreferences.getInstance();
  return _readIds(prefs, hiddenNotificationIdsKey);
}

Future<Set<String>> loadReadMentorReplyIds() async {
  final prefs = await SharedPreferences.getInstance();
  return _readIds(prefs, readMentorReplyIdsKey);
}

Future<Set<String>> loadHiddenMentorReplyIds() async {
  final prefs = await SharedPreferences.getInstance();
  return _readIds(prefs, hiddenMentorReplyIdsKey);
}

Future<void> markNotificationRead(CohortMessageModel message) async {
  final prefs = await SharedPreferences.getInstance();
  final readIds = await _readIds(prefs, readNotificationIdsKey);
  readIds.add(message.id);
  await _writeIds(prefs, readNotificationIdsKey, readIds);
}

Future<void> markNotificationsRead(
  Iterable<CohortMessageModel> messages,
) async {
  final prefs = await SharedPreferences.getInstance();
  final readIds = await _readIds(prefs, readNotificationIdsKey);
  for (final message in messages) {
    readIds.add(message.id);
  }
  await _writeIds(prefs, readNotificationIdsKey, readIds);
}

Future<void> markMentorRepliesRead(Iterable<MentorChatMessage> replies) async {
  final prefs = await SharedPreferences.getInstance();
  final readIds = await _readIds(prefs, readMentorReplyIdsKey);
  for (final reply in replies) {
    if (reply.id.trim().isNotEmpty) {
      readIds.add(reply.id);
    }
  }
  await _writeIds(prefs, readMentorReplyIdsKey, readIds);
}

Future<void> clearNotifications(Iterable<CohortMessageModel> messages) async {
  final prefs = await SharedPreferences.getInstance();
  final hiddenIds = await _readIds(prefs, hiddenNotificationIdsKey);
  final readIds = await _readIds(prefs, readNotificationIdsKey);
  for (final message in messages) {
    hiddenIds.add(message.id);
    readIds.add(message.id);
  }
  await _writeIds(prefs, hiddenNotificationIdsKey, hiddenIds);
  await _writeIds(prefs, readNotificationIdsKey, readIds);
}

Future<void> clearMentorReplyNotifications(
  Iterable<MentorChatMessage> replies,
) async {
  final prefs = await SharedPreferences.getInstance();
  final hiddenIds = await _readIds(prefs, hiddenMentorReplyIdsKey);
  final readIds = await _readIds(prefs, readMentorReplyIdsKey);
  for (final reply in replies) {
    if (reply.id.trim().isEmpty) continue;
    hiddenIds.add(reply.id);
    readIds.add(reply.id);
  }
  await _writeIds(prefs, hiddenMentorReplyIdsKey, hiddenIds);
  await _writeIds(prefs, readMentorReplyIdsKey, readIds);
}

final cohortMessagesProvider =
    StreamProvider.autoDispose<List<CohortMessageModel>>((ref) async* {
      final dashboard = await ref.watch(dashboardSnapshotProvider.future);
      // Only the student's own intake: the rules let a student read just
      // that one, so any other intake's updates would fail the whole screen.
      final profile = dashboard.profile;
      final cohortKey = (profile.cohortKey ?? profile.cohortId ?? '').trim();
      if (cohortKey.isEmpty) {
        yield <CohortMessageModel>[];
        return;
      }

      yield* ref
          .watch(cohortRepositoryProvider)
          .watchMessagesForCohort(cohortKey)
          .transform(
            StreamTransformer.fromHandlers(
              handleError: (error, stack, sink) {
                // Not in that intake (yet): no updates, not an error screen.
                if (error is FirebaseException &&
                    error.code == 'permission-denied') {
                  sink.add(const <CohortMessageModel>[]);
                } else {
                  sink.addError(error, stack);
                }
              },
            ),
          );
    });

final unreadMessagesCountProvider = FutureProvider.autoDispose<int>((
  ref,
) async {
  final prefs = await SharedPreferences.getInstance();
  final messages = ref
      .watch(cohortMessagesProvider)
      .maybeWhen(data: (items) => items, orElse: () => <CohortMessageModel>[]);
  final hiddenIds = await _readIds(prefs, hiddenNotificationIdsKey);
  final readIds = await _readIds(prefs, readNotificationIdsKey);
  final readMentorReplyIds = await _readIds(prefs, readMentorReplyIdsKey);
  final hiddenMentorReplyIds = await _readIds(prefs, hiddenMentorReplyIdsKey);
  final visibleMessages = messages
      .where((msg) => !hiddenIds.contains(msg.id))
      .toList();
  final mentorMessages = ref
      .watch(
        mentorRequestsProvider(
          const MentorConversationQuery(sessionId: null, conversationId: null),
        ),
      )
      .maybeWhen(data: (items) => items, orElse: () => <MentorChatMessage>[]);
  final unreadMentorReplies = mentorMessages.where(
    (reply) =>
        reply.isAdmin &&
        !readMentorReplyIds.contains(reply.id) &&
        !hiddenMentorReplyIds.contains(reply.id),
  );

  final lastRead = prefs.getInt('lastReadMessages') ?? 0;
  final unreadMessages =
      visibleMessages
          .where(
            (msg) =>
                !readIds.contains(msg.id) &&
                msg.createdAt.isAfter(
                  DateTime.fromMillisecondsSinceEpoch(lastRead),
                ),
          )
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  final unreadCount = unreadMessages.length + unreadMentorReplies.length;

  if (unreadMessages.isNotEmpty) {
    final latestUnreadAt =
        unreadMessages.first.createdAt.millisecondsSinceEpoch;
    final lastNotified = prefs.getInt('lastNotifiedMessages') ?? 0;

    if (latestUnreadAt > lastNotified && latestUnreadAt > _announcedUpdatesAt) {
      _announcedUpdatesAt = latestUnreadAt;
      await prefs.setInt('lastNotifiedMessages', latestUnreadAt);
      if (ref.read(settingsProvider).notifications) {
        await NotificationService().showNewMessageNotification(
          payload: '/community/messages',
        );
      }
    }
  }

  return unreadCount;
});

final mentorReplyNotificationListenerProvider = Provider<void>((ref) {
  ref.listen<AsyncValue<List<MentorChatMessage>>>(
    mentorRequestsProvider(
      const MentorConversationQuery(sessionId: null, conversationId: null),
    ),
    (_, next) async {
      final settings = ref.read(settingsProvider);
      if (!settings.notifications) return;

      final messages = next.maybeWhen(
        data: (items) => items,
        orElse: () => const <MentorChatMessage>[],
      );
      final adminReplies = messages.where((item) => item.isAdmin).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      if (adminReplies.isEmpty) return;

      final latest = adminReplies.first;
      if (!_announcedReplyIds.add(latest.id)) return;
      final prefs = await SharedPreferences.getInstance();
      final readMentorReplyIds = await _readIds(prefs, readMentorReplyIdsKey);
      if (readMentorReplyIds.contains(latest.id)) return;
      final lastNotifiedReplyId = prefs.getString(
        'mentor.lastNotifiedAdminReplyId',
      );
      if (lastNotifiedReplyId == latest.id) return;

      await prefs.setString('mentor.lastNotifiedAdminReplyId', latest.id);
      await NotificationService().showNotification(
        title: 'Gideon replied',
        body: latest.body.replaceAll('`', ''),
        payload: '/mentor',
      );
    },
  );
});
