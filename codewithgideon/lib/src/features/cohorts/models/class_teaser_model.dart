import '../presentation/session_status.dart';

/// The next class, for students who haven't paid yet. The server sends only
/// this; the class itself (join link, recording) stays hidden from them.
class ClassTeaser {
  const ClassTeaser({
    required this.title,
    required this.week,
    required this.startsAt,
    required this.timeTba,
  });

  final String title;
  final int week;
  final DateTime startsAt;
  final bool timeTba;

  static ClassTeaser? fromMap(Map<Object?, Object?>? data) {
    final startsAtMs = (data?['startsAtMs'] as num?)?.toInt();
    if (data == null || startsAtMs == null) return null;
    return ClassTeaser(
      title: '${data['title'] ?? 'Live class'}',
      week: (data['week'] as num?)?.toInt() ?? 1,
      startsAt: DateTime.fromMillisecondsSinceEpoch(startsAtMs),
      timeTba: data['timeTba'] == true,
    );
  }

  /// "Week 2 · Wed 6 Jan · 7:00 pm".
  String get when =>
      'Week $week · ${classDay(startsAt)} · ${timeTba ? 'time to be confirmed' : classTime(startsAt)}';
}
