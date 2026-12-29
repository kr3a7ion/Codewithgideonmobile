import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../../../core/network/api_client.dart';
import '../models/active_cohort_model.dart';
import '../models/cohort_message_model.dart';
import '../models/cohort_session_model.dart';

/// Updates store their time as milliseconds; older ones may hold a timestamp.
DateTime parseCreatedAt(Object? raw) => switch (raw) {
  final Timestamp value => value.toDate(),
  final num value => DateTime.fromMillisecondsSinceEpoch(value.toInt()),
  _ => DateTime.tryParse('$raw') ?? DateTime.now(),
};

class CohortRepository {
  CohortRepository({
    required ApiClient apiClient,
    required FirebaseFirestore firebaseFirestore,
  }) : _apiClient = apiClient,
       _firebaseFirestore = firebaseFirestore;

  final ApiClient _apiClient;
  final FirebaseFirestore _firebaseFirestore;

  Future<ActiveCohortModel> getActiveCohortForPath(String pathId) {
    return _apiClient.simulateRequest(() async {
      final doc = await _firebaseFirestore
          .collection('activeCohorts')
          .doc(pathId)
          .get();
      if (doc.exists) {
        final data = doc.data()!;
        return ActiveCohortModel(
          pathId: (data['pathId'] as String?) ?? pathId,
          pathTitle: (data['path'] as String?) ?? 'Unknown Path',
          cohortId: (data['cohortId'] as String?) ?? 'CWG-DEFAULT',
          cohortKey: (data['cohortKey'] as String?) ?? 'CWG-DEFAULT',
          label: (data['label'] as String?) ?? 'Current intake',
          seasonKey: (data['seasonKey'] as String?) ?? '',
        );
      }
      throw StateError('Your active class group is not ready yet.');
    });
  }

  Stream<List<CohortMessageModel>> watchMessagesForCohort(String cohortKey) {
    return _firebaseFirestore
        .collection('cohorts')
        .doc(cohortKey)
        .collection('messages')
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snapshot) {
          if (snapshot.docs.isEmpty) return <CohortMessageModel>[];

          return snapshot.docs.map((doc) {
            final data = doc.data();
            return CohortMessageModel(
              id: doc.id,
              cohortId: cohortKey,
              cohortLabel: (data['cohortLabel'] as String?) ?? '',
              title: (data['title'] as String?) ?? 'Announcement',
              body: (data['body'] as String?) ?? '',
              ctaLabel: (data['ctaLabel'] as String?) ?? '',
              ctaUrl: (data['ctaUrl'] as String?) ?? '',
              sentBy: (data['sentBy'] as String?) ?? 'Admin',
              createdAt: parseCreatedAt(data['createdAt']),
            );
          }).toList();
        });
  }

  /// Published sessions for the student's path up to the weeks they paid
  /// for. The filters match the security rules, so the query is allowed, and
  /// match the composite index (pathId, isPublished, week) in
  /// firestore.indexes.json of the web repo.
  Future<List<CohortSessionModel>> getUnlockedSessions({
    required String cohortKey,
    required String pathId,
    required int paidWeeks,
  }) async {
    if (cohortKey.trim().isEmpty || pathId.trim().isEmpty || paidWeeks < 1) {
      return <CohortSessionModel>[];
    }
    try {
      final snapshot = await _firebaseFirestore
          .collection('cohorts')
          .doc(cohortKey)
          .collection('sessions')
          .where('pathId', isEqualTo: pathId)
          .where('isPublished', isEqualTo: true)
          .where('week', isLessThanOrEqualTo: paidWeeks)
          .orderBy('week')
          .get();
      return _mapSessions(cohortKey, snapshot.docs);
    } on FirebaseException catch (error) {
      // The rules refuse classes the student can't see (not paid, another
      // intake). Like the website, show no classes instead of failing the
      // whole screen; everything else on Today and Me still loads.
      if (error.code != 'permission-denied') rethrow;
      debugPrint('Classes refused for cohort $cohortKey: ${error.message}');
      return <CohortSessionModel>[];
    }
  }

  List<CohortSessionModel> _mapSessions(
    String cohortKey,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    return docs.map((doc) {
      final data = doc.data();
      final startsAtRaw = data['startsAt'];
      final endsAtRaw = data['endsAt'];
      final startsAt = startsAtRaw is Timestamp
          ? startsAtRaw.toDate()
          : DateTime.tryParse('${data['startsAt']}') ?? DateTime.now();
      final endsAt = endsAtRaw is Timestamp
          ? endsAtRaw.toDate()
          : DateTime.tryParse('${data['endsAt']}') ??
                startsAt.add(
                  Duration(
                    minutes: (data['durationMins'] as num?)?.toInt() ?? 60,
                  ),
                );

      return CohortSessionModel(
        id: doc.id,
        cohortKey: cohortKey,
        week: (data['week'] as num?)?.toInt() ?? 1,
        pathId: (data['pathId'] as String?) ?? '',
        pathTitle: (data['path'] as String?) ?? 'Unknown Path',
        title: (data['title'] as String?) ?? 'Session',
        startsAt: startsAt,
        endsAt: endsAt,
        joinUrl: (data['joinUrl'] as String?) ?? '',
        // Support a few likely field names so Firebase can evolve without
        // breaking the student dashboard contract.
        recordingUrl:
            (data['recordingUrl'] as String?) ??
            (data['youtubeUrl'] as String?) ??
            (data['recordedUrl'] as String?) ??
            (data['recordingLink'] as String?) ??
            '',
        notes: (data['notes'] as String?) ?? '',
        isPublished: (data['isPublished'] as bool?) ?? false,
        timeTba: data['timeTba'] == true,
      );
    }).toList()..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  }
}
