import 'package:intl/intl.dart';

import '../models/cohort_session_model.dart';

enum SessionActionState {
  joinLive,
  startsSoon,
  watchRecording,
  awaitingRecording,
  awaitingJoinLink,
}

class SessionStatusSnapshot {
  const SessionStatusSnapshot({
    required this.actionState,
    required this.statusLabel,
    required this.countdownLabel,
    required this.scheduleLabel,
  });

  final SessionActionState actionState;
  final String statusLabel;
  final String? countdownLabel;
  final String scheduleLabel;

  bool get isJoinEnabled => actionState == SessionActionState.joinLive;
  bool get isRecordingReady => actionState == SessionActionState.watchRecording;
  bool get isUpcoming => actionState == SessionActionState.startsSoon;
}

SessionStatusSnapshot resolveSessionStatus(
  CohortSessionModel session, {
  DateTime? now,
}) {
  final referenceTime = now ?? DateTime.now();
  if (session.timeTba) return _resolveTbaStatus(session, referenceTime);
  final scheduleLabel =
      '${classDay(session.startsAt)} · ${classTimeRange(session.startsAt, session.endsAt)}';
  final countdownLabel = session.startsAt.isAfter(referenceTime)
      ? _countdownLabel(session.startsAt, referenceTime)
      : null;

  // Keep the rules in one place so dashboard hero, classes, and player flows
  // all react to the same Firebase session timing.
  if (_isSessionLive(session, referenceTime) && session.hasJoinUrl) {
    return SessionStatusSnapshot(
      actionState: SessionActionState.joinLive,
      statusLabel: 'Live now',
      countdownLabel: null,
      scheduleLabel: scheduleLabel,
    );
  }

  if (!session.startsAt.isAfter(referenceTime) && session.hasRecordingUrl) {
    return SessionStatusSnapshot(
      actionState: SessionActionState.watchRecording,
      statusLabel: 'Recording ready',
      countdownLabel: null,
      scheduleLabel: scheduleLabel,
    );
  }

  if (session.startsAt.isAfter(referenceTime) && session.hasJoinUrl) {
    return SessionStatusSnapshot(
      actionState: SessionActionState.startsSoon,
      statusLabel: countdownLabel ?? 'Class starts soon',
      countdownLabel: countdownLabel,
      scheduleLabel: scheduleLabel,
    );
  }

  if (session.endsAt.isBefore(referenceTime)) {
    return SessionStatusSnapshot(
      actionState: SessionActionState.awaitingRecording,
      statusLabel: 'Awaiting recording',
      countdownLabel: null,
      scheduleLabel: scheduleLabel,
    );
  }

  return SessionStatusSnapshot(
    actionState: SessionActionState.awaitingJoinLink,
    statusLabel: countdownLabel ?? 'Awaiting join link',
    countdownLabel: countdownLabel,
    scheduleLabel: scheduleLabel,
  );
}

bool isSessionLive(CohortSessionModel session, {DateTime? now}) {
  return _isSessionLive(session, now ?? DateTime.now());
}

/// "Tue 4 Nov", the design's way of writing a class day.
String classDay(DateTime day, {bool weekday = true}) =>
    DateFormat(weekday ? 'EEE d MMM' : 'd MMM').format(day);

/// "7:00 pm".
String classTime(DateTime time) =>
    DateFormat('h:mm a').format(time).toLowerCase();

/// "7:00 – 8:30 pm", or "11:00 am – 12:30 pm" across noon.
String classTimeRange(DateTime start, DateTime end) {
  final from = classTime(start);
  final to = classTime(end);
  if (from.substring(from.length - 2) == to.substring(to.length - 2)) {
    return '${from.substring(0, from.length - 3)} – $to';
  }
  return '$from – $to';
}

/// Date and time of a class for lists and cards, e.g. "Tue 4 Nov · 7:00 pm",
/// or "Tue 4 Nov · Time TBA" when the hour isn't set yet.
String formatSessionWhen(CohortSessionModel session, {bool weekday = true}) {
  final date = classDay(session.startsAt, weekday: weekday);
  if (session.timeTba) return '$date · Time TBA';
  return '$date · ${classTime(session.startsAt)}';
}

/// "Time to be announced": the day is known, the hour isn't. Like the web, the
/// whole day counts as the class: never live or counting down, and the join
/// link works all that day.
SessionStatusSnapshot _resolveTbaStatus(
  CohortSessionModel session,
  DateTime now,
) {
  final day = DateTime(
    session.startsAt.year,
    session.startsAt.month,
    session.startsAt.day,
  );
  final dayEnd = day.add(const Duration(days: 1));
  final scheduleLabel =
      '${classDay(day)} · Time to be announced';
  final isToday = !now.isBefore(day) && now.isBefore(dayEnd);

  if (isToday && session.hasJoinUrl) {
    return SessionStatusSnapshot(
      actionState: SessionActionState.joinLive,
      statusLabel: 'Today • time to be announced',
      countdownLabel: null,
      scheduleLabel: scheduleLabel,
    );
  }
  if (!now.isBefore(dayEnd)) {
    return SessionStatusSnapshot(
      actionState: session.hasRecordingUrl
          ? SessionActionState.watchRecording
          : SessionActionState.awaitingRecording,
      statusLabel: session.hasRecordingUrl
          ? 'Recording ready'
          : 'Awaiting recording',
      countdownLabel: null,
      scheduleLabel: scheduleLabel,
    );
  }
  return SessionStatusSnapshot(
    actionState: SessionActionState.awaitingJoinLink,
    statusLabel: isToday
        ? 'Today • time to be announced'
        : 'Time to be announced',
    countdownLabel: null,
    scheduleLabel: scheduleLabel,
  );
}

String _countdownLabel(DateTime startsAt, DateTime now) {
  final difference = startsAt.difference(now);
  final minutes = difference.inMinutes;
  if (minutes <= 0) return 'Starting now';
  if (minutes < 60) return 'Starting in $minutes min';
  final hours = minutes ~/ 60;
  final remainingMinutes = minutes % 60;
  if (remainingMinutes == 0) return 'Starting in ${hours}h';
  return 'Starting in ${hours}h ${remainingMinutes}m';
}

bool _isSessionLive(CohortSessionModel session, DateTime now) {
  if (session.timeTba) return false;
  return !session.startsAt.isAfter(now) && !session.endsAt.isBefore(now);
}

/// A Google Calendar "add event" link for a class. Opens the Calendar app on
/// Android, or the browser elsewhere; no calendar permission needed.
Uri addToCalendarUri(CohortSessionModel session) {
  String stamp(DateTime time) =>
      '${DateFormat("yyyyMMdd'T'HHmmss").format(time.toUtc())}Z';
  return Uri.https('calendar.google.com', '/calendar/render', {
    'action': 'TEMPLATE',
    'text': 'Code with Gideon: ${session.title}',
    'dates': session.timeTba
        ? '${DateFormat('yyyyMMdd').format(session.startsAt)}/'
              '${DateFormat('yyyyMMdd').format(session.startsAt.add(const Duration(days: 1)))}'
        : '${stamp(session.startsAt)}/${stamp(session.endsAt)}',
    'details': session.hasJoinUrl
        ? 'Join: ${session.joinUrl}'
        : 'Join from the Code with Gideon app.',
  });
}
