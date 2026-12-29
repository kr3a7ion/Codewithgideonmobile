import 'package:codewithgideon/src/features/community/models/mentor_request_model.dart';
import 'package:codewithgideon/src/features/community/state/community_notifications_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

MentorChatMessage reply(String id) => MentorChatMessage(
  id: id,
  conversationId: 'c',
  sessionId: 'general',
  body: 'Hi',
  senderType: MentorChatSenderType.admin,
  senderName: 'Gideon',
  createdAt: DateTime(2026, 12, 1),
);

void main() {
  // Markers saved by a version that didn't separate students.
  setUp(
    () => SharedPreferences.setMockInitialValues({
      readMentorReplyIdsKey: ['old'],
    }),
  );

  test('old markers move to the student signed in, not to the next', () async {
    currentPrefsUid = () => 'alice';
    expect(await loadReadMentorReplyIds(), {'old'});
    currentPrefsUid = () => 'bob';
    expect(await loadReadMentorReplyIds(), isEmpty);
    currentPrefsUid = () => 'alice';
    expect(await loadReadMentorReplyIds(), {'old'});
  });

  test('marking a reply read touches only that student', () async {
    currentPrefsUid = () => 'alice';
    await markMentorRepliesRead([reply('new')]);
    expect(await loadReadMentorReplyIds(), {'old', 'new'});
    currentPrefsUid = () => 'bob';
    expect(await loadReadMentorReplyIds(), isEmpty);
  });

  test('clearing a reply hides it only for that student', () async {
    currentPrefsUid = () => 'alice';
    await clearMentorReplyNotifications([reply('new')]);
    expect(await loadHiddenMentorReplyIds(), {'new'});
    currentPrefsUid = () => 'bob';
    expect(await loadHiddenMentorReplyIds(), isEmpty);
  });

  test('signed out still works, on the shared key', () async {
    currentPrefsUid = () => null;
    expect(await loadReadMentorReplyIds(), {'old'});
  });
}
