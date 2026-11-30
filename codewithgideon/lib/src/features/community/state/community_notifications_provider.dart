import 'dart:async';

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

Future<Set<String>> loadReadNotificationIds() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getStringList(readNotificationIdsKey)?.toSet() ?? <String>{};
}

Future<Set<String>> loadHiddenNotificationIds() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getStringList(hiddenNotificationIdsKey)?.toSet() ?? <String>{};
}

Future<Set<String>> loadReadMentorReplyIds() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getStringList(readMentorReplyIdsKey)?.toSet() ?? <String>{};
}

Future<Set<String>> loadHiddenMentorReplyIds() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getStringList(hiddenMentorReplyIdsKey)?.toSet() ?? <String>{};
}

Future<void> markNotificationRead(CohortMessageModel message) async {
  final prefs = await SharedPreferences.getInstance();
  final readIds =
      prefs.getStringList(readNotificationIdsKey)?.toSet() ?? <String>{};
  readIds.add(message.id);
  await prefs.setStringList(readNotificationIdsKey, readIds.toList());
}

Future<void> markNotificationsRead(
  Iterable<CohortMessageModel> messages,
) async {
  final prefs = await SharedPreferences.getInstance();
  final readIds =
      prefs.getStringList(readNotificationIdsKey)?.toSet() ?? <String>{};
  for (final message in messages) {
    readIds.add(message.id);
  }
  await prefs.setStringList(readNotificationIdsKey, readIds.toList());
}

Future<void> markMentorRepliesRead(Iterable<MentorChatMessage> replies) async {
  final prefs = await SharedPreferences.getInstance();
  final readIds =
      prefs.getStringList(readMentorReplyIdsKey)?.toSet() ?? <String>{};
  for (final reply in replies) {
    if (reply.id.trim().isNotEmpty) {
      readIds.add(reply.id);
    }
  }
  await prefs.setStringList(readMentorReplyIdsKey, readIds.toList());
}

Future<void> clearNotifications(Iterable<CohortMessageModel> messages) async {
  final prefs = await SharedPreferences.getInstance();
  final hiddenIds =
      prefs.getStringList(hiddenNotificationIdsKey)?.toSet() ?? <String>{};
  final readIds =
      prefs.getStringList(readNotificationIdsKey)?.toSet() ?? <String>{};
  for (final message in messages) {
    hiddenIds.add(message.id);
    readIds.add(message.id);
  }
  await prefs.setStringList(hiddenNotificationIdsKey, hiddenIds.toList());
  await prefs.setStringList(readNotificationIdsKey, readIds.toList());
}

Future<void> clearMentorReplyNotifications(
  Iterable<MentorChatMessage> replies,
) async {
  final prefs = await SharedPreferences.getInstance();
  final hiddenIds =
      prefs.getStringList(hiddenMentorReplyIdsKey)?.toSet() ?? <String>{};
  final readIds =
      prefs.getStringList(readMentorReplyIdsKey)?.toSet() ?? <String>{};
  for (final reply in replies) {
    if (reply.id.trim().isEmpty) continue;
    hiddenIds.add(reply.id);
    readIds.add(reply.id);
  }
  await prefs.setStringList(hiddenMentorReplyIdsKey, hiddenIds.toList());
  await prefs.setStringList(readMentorReplyIdsKey, readIds.toList());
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
  final hiddenIds =
      prefs.getStringList(hiddenNotificationIdsKey)?.toSet() ?? <String>{};
  final readIds =
      prefs.getStringList(readNotificationIdsKey)?.toSet() ?? <String>{};
  final readMentorReplyIds =
      prefs.getStringList(readMentorReplyIdsKey)?.toSet() ?? <String>{};
  final hiddenMentorReplyIds =
      prefs.getStringList(hiddenMentorReplyIdsKey)?.toSet() ?? <String>{};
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
      final readMentorReplyIds =
          prefs.getStringList(readMentorReplyIdsKey)?.toSet() ?? <String>{};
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
