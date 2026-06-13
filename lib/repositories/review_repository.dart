// lib/repositories/review_repository.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/review_model.dart';

class ReviewRepository {
  ReviewRepository._();

  static final ReviewRepository instance = ReviewRepository._();

  CollectionReference<Map<String, dynamic>> get _coll =>
      FirebaseFirestore.instance.collection('reviews');

  /// Add a new review and atomically update therapist aggregates (rating, reviews) if docId is known.
  Future<void> addReview({
    required String therapistUid,
    String? therapistDocId,
    required String userId,
    String? userEmail,
    required String userName,
    required int rating, // 1..5
    required String text,
  }) async {
    final payload = ReviewModel(
      id: '_',
      therapistUid: therapistUid,
      therapistDocId: therapistDocId,
      userId: userId,
      userEmail: userEmail,
      authorName: userName,
      rating: rating.clamp(1, 5),
      text: text.trim(),
      createdAt: null,
    ).toMapForCreate();

    // 1) Write review
    await _coll.add(payload);

    // 2) Update therapist aggregates using rolling average
    if (therapistDocId != null && therapistDocId.isNotEmpty) {
      final tRef = FirebaseFirestore.instance.collection('therapists').doc(
          therapistDocId);
      await FirebaseFirestore.instance.runTransaction((tx) async {
        final snap = await tx.get(tRef);
        if (!snap.exists) return;

        final m = (snap.data() as Map<String, dynamic>?) ?? {};
        final prevCount = ((m['reviews'] as num?) ?? 0).toInt();
        final prevAvg = (m['rating'] is num)
            ? (m['rating'] as num).toDouble()
            : 0.0;

        final newCount = prevCount + 1;
        final newAvg = ((prevAvg * prevCount) + rating) / newCount;

        tx.update(tRef, {
          'reviews': newCount,
          'rating': newAvg,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });
    }
  }

  /// Fetch recent reviews. If composite index is missing, we fallback to non-ordered query and sort locally.
  Future<List<ReviewModel>> fetchRecentReviews({
    required String therapistUid,
    int limit = 50,
  }) async {
    try {
      final q = _coll
          .where('therapistId', isEqualTo: therapistUid)
          .orderBy('createdAt', descending: true)
          .limit(limit);

      final snap = await q.get();
      return snap.docs.map((d) => ReviewModel.fromDoc(d)).toList();
    } on FirebaseException catch (e) {
      // Index missing fallback: fetch without orderBy, then sort locally
      if (e.code == 'failed-precondition') {
        if (kDebugMode) {
          debugPrint(
              '[ReviewRepository] Missing index; using fallback without orderBy.');
        }
        final snap = await _coll
            .where('therapistId', isEqualTo: therapistUid)
            .get();
        final list = snap.docs.map((d) => ReviewModel.fromDoc(d)).toList();
        list.sort((a, b) {
          final ad = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          final bd = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          return bd.compareTo(ad); // desc
        });
        return list.take(limit).toList();
      }
      rethrow;
    } catch (e) {
      if (kDebugMode) debugPrint(
          '[ReviewRepository] fetchRecentReviews error: $e');
      return const [];
    }
  }

  /// Optional live stream (will still need index if you keep orderBy).
  Stream<List<ReviewModel>> streamReviews({
    required String therapistUid,
    int limit = 50,
  }) {
    final q = _coll
        .where('therapistId', isEqualTo: therapistUid)
        .orderBy('createdAt', descending: true)
        .limit(limit);
    return q.snapshots().map((s) =>
        s.docs.map((d) => ReviewModel.fromDoc(d)).toList());
  }

  /// Optional: aggregation via client window (if therapist doc lacks rating/reviews).
  Future<({double avg, int count})> aggregates({
    required String therapistUid,
    int window = 500,
  }) async {
    final list = await fetchRecentReviews(
        therapistUid: therapistUid, limit: window);
    final count = list.length;
    if (count == 0) return (avg: 0.0, count: 0);

    final sum = list.fold<double>(0.0, (s, r) => s + r.rating.toDouble());
    return (avg: sum / count, count: count);
  }
}
