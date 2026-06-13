import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import '../models/therapist_model.dart';

class TherapistRepository {
  TherapistRepository._();
  static final TherapistRepository instance = TherapistRepository._();

  final FirebaseFirestore _db = FirebaseFirestore.instance;

  /// Fallback sample data (used when Firestore fails / offline-first demo)
  final List<Therapist> _samples = [
    Therapist(
      uid: 't1',
      name: 'Dr. Jordan Blake',
      title: 'Licensed Therapist • CBT Specialist',
      bio:
      'I help clients manage anxiety and stress through evidence-based CBT and mindfulness techniques.',
      price: 55,
      currency: 'USD',
      sessionMinutes: 50,
      experienceYears: 7,
      specialties: const ['Anxiety', 'CBT', 'Stress'],
      modalities: const ['CBT', 'Mindfulness'],
      education: const ['PhD, Clinical Psychology — NYU'],
      languages: const ['English', 'Urdu'],
      telehealth: true,
      inPerson: false,
      rating: 4.9,
      reviewsCount: 120,
      avatar: 'JB',
      photoUrl: null,
      licenseVerified: true,
      licenseNumber: 'NY-123456',
      introVideoUrl: null,
      availableSlots: const ['2025-08-18T16:00:00Z', '2025-08-18T19:30:00Z'],
      updatedAt: DateTime(2025, 1, 1),
    ),
    Therapist(
      uid: 't2',
      name: 'Dr. Mina Patel',
      title: 'Couples • EFT',
      bio: 'Helping couples reconnect and communicate effectively using EFT.',
      price: 60,
      currency: 'USD',
      sessionMinutes: 50,
      experienceYears: 6,
      specialties: const ['Couples', 'EFT'],
      modalities: const ['EFT'],
      education: const ['PsyD, Couples Therapy — Stanford'],
      languages: const ['English', 'Hindi'],
      telehealth: true,
      inPerson: true,
      rating: 4.8,
      reviewsCount: 98,
      avatar: 'MP',
      photoUrl: null,
      licenseVerified: true,
      licenseNumber: 'CA-987654',
      introVideoUrl: 'https://example.com/intro-mina',
      availableSlots: const ['2025-08-19T10:00:00Z', '2025-08-19T13:30:00Z'],
      updatedAt: DateTime(2025, 1, 2),
    ),
    Therapist(
      uid: 't3',
      name: 'Dr. Omar Khan',
      title: 'ACT • Depression',
      bio: 'Acceptance & Commitment Therapy focused on values-driven living.',
      price: 45,
      currency: 'USD',
      sessionMinutes: 45,
      experienceYears: 5,
      specialties: const ['Depression', 'ACT'],
      modalities: const ['ACT'],
      education: const ['M.S., Counseling — UCL'],
      languages: const ['English', 'Urdu'],
      telehealth: true,
      inPerson: false,
      rating: 4.7,
      reviewsCount: 77,
      avatar: 'OK',
      photoUrl: null,
      licenseVerified: false,
      introVideoUrl: null,
      availableSlots: const ['2025-08-20T15:00:00Z'],
      updatedAt: DateTime(2025, 1, 3),
    ),
  ];

  Future<T> _tryOrFallback<T>({
    required Future<T> Function() run,
    required T Function() fallback,
  }) async {
    try {
      return await run();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[TherapistRepository] Falling back due to error: $e');
      }
      return fallback();
    }
  }

  /// Create or update therapist profile document.
  /// - Ensures `nameLower` exists
  /// - Writes both `pricePerSession` and `price`
  /// - Sets `updatedAt` server timestamp
  Future<void> upsertTherapist(Therapist t) async {
    final map = t.toMap()
      ..['nameLower'] = t.name.toLowerCase().trim()
      ..['updatedAt'] = FieldValue.serverTimestamp();

    await _tryOrFallback<void>(
      run: () => _db.collection('therapists').doc(t.uid).set(
        map,
        SetOptions(merge: true),
      ),
      fallback: () {
        final idx = _samples.indexWhere((s) => s.uid == t.uid);
        final nowCopy = t.copyWith(updatedAt: DateTime.now());
        if (idx == -1) {
          _samples.add(nowCopy);
        } else {
          _samples[idx] = nowCopy;
        }
      },
    );
  }

  /// Fetch one by UID (doc id) or return null if not found.
  Future<Therapist?> getTherapist(String uid) async {
    return _tryOrFallback<Therapist?>(
      run: () async {
        final doc = await _db.collection('therapists').doc(uid).get();
        if (!doc.exists) return null;
        return Therapist.fromSnapshot(doc);
      },
      fallback: () =>
          _samples.firstWhere((e) => e.uid == uid, orElse: () => _samples.first),
    );
  }

  /// Fetch by *either* doc id or `uid` field (handy when ids vary).
  Future<Therapist?> getByAnyIdentifier(String idOrUid) async {
    return _tryOrFallback<Therapist?>(
      run: () async {
        // Try direct doc first
        final direct = await _db.collection('therapists').doc(idOrUid).get();
        if (direct.exists) return Therapist.fromSnapshot(direct);

        // Try query by uid field
        final q = await _db
            .collection('therapists')
            .where('uid', isEqualTo: idOrUid)
            .limit(1)
            .get();
        if (q.docs.isEmpty) return null;
        return Therapist.fromSnapshot(q.docs.first);
      },
      fallback: () => _samples.firstWhere(
            (e) => e.uid == idOrUid,
        orElse: () => _samples.first,
      ),
    );
  }

  /// Featured therapists (simple order by rating desc; ties by reviews).
  Future<List<Therapist>> getFeatured({int limit = 10}) async {
    return _tryOrFallback<List<Therapist>>(
      run: () async {
        final q = await _db
            .collection('therapists')
            .orderBy('rating', descending: true)
            .limit(limit)
            .get();
        var items = q.docs.map((d) => Therapist.fromSnapshot(d)).toList();

        // Stable tie-breaker on reviews/reviewsCount if present
        items.sort((a, b) {
          final cmp = b.rating.compareTo(a.rating);
          if (cmp != 0) return cmp;
          return (b.reviewsCount).compareTo(a.reviewsCount);
        });
        return items;
      },
      fallback: () {
        final sorted = [..._samples]
          ..sort((a, b) {
            final cmp = b.rating.compareTo(a.rating);
            if (cmp != 0) return cmp;
            return b.reviewsCount.compareTo(a.reviewsCount);
          });
        return sorted.take(limit).toList();
      },
    );
  }

  /// Simple text search across name/title/specialties (client-side fallback).
  /// Firestore variant uses `nameLower` prefix. Keep both paths.
  Future<List<Therapist>> search({
    required String query,
    int limit = 20,
  }) async {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return getFeatured(limit: limit);

    return _tryOrFallback<List<Therapist>>(
      run: () async {
        // Prefix search using nameLower
        final snap = await _db
            .collection('therapists')
            .where('nameLower', isGreaterThanOrEqualTo: q)
            .where('nameLower', isLessThanOrEqualTo: '$q\uf8ff')
            .limit(limit)
            .get();

        final docs = snap.docs.map((d) => Therapist.fromSnapshot(d)).toList();
        if (docs.isNotEmpty) return docs;

        // Optional: specialties array fallback (requires index)
        try {
          final s2 = await _db
              .collection('therapists')
              .where('specialties', arrayContains: query)
              .limit(limit)
              .get();
          if (s2.docs.isNotEmpty) {
            return s2.docs.map((d) => Therapist.fromSnapshot(d)).toList();
          }
        } catch (_) {/* ignore */}

        // Fallback to rating
        final featured = await _db
            .collection('therapists')
            .orderBy('rating', descending: true)
            .limit(limit)
            .get();
        return featured.docs.map((d) => Therapist.fromSnapshot(d)).toList();
      },
      fallback: () {
        final res = _samples.where((t) {
          final hay = [
            t.name.toLowerCase(),
            t.title.toLowerCase(),
            t.bio.toLowerCase(),
            ...t.specialties.map((e) => e.toLowerCase()),
            ...t.modalities.map((e) => e.toLowerCase()),
          ].join(' ');
          return hay.contains(q);
        }).toList();
        if (res.isEmpty) {
          final sorted = [..._samples]
            ..sort((a, b) {
              final cmp = b.rating.compareTo(a.rating);
              if (cmp != 0) return cmp;
              return b.reviewsCount.compareTo(a.reviewsCount);
            });
          return sorted.take(limit).toList();
        }
        return res.take(limit).toList();
      },
    );
  }


  /// Paged list (prefers `updatedAt` desc; falls back to `rating` if needed).
  Future<({List<Therapist> items, DocumentSnapshot? last})> listPaged({
    int limit = 20,
    DocumentSnapshot? startAfter,
  }) async {
    return _tryOrFallback(
      run: () async {
        Query<Map<String, dynamic>> q = _db
            .collection('therapists')
            .orderBy('updatedAt', descending: true)
            .limit(limit);
        if (startAfter != null) q = q.startAfterDocument(startAfter);
        final snap = await q.get();
        if (snap.docs.isEmpty) {
          // fallback path if no updatedAt exists
          final snap2 = await _db
              .collection('therapists')
              .orderBy('rating', descending: true)
              .limit(limit)
              .get();
          return (
          items: snap2.docs.map((d) => Therapist.fromSnapshot(d)).toList(),
          last: snap2.docs.isEmpty ? null : snap2.docs.last
          );
        }
        return (
        items: snap.docs.map((d) => Therapist.fromSnapshot(d)).toList(),
        last: snap.docs.last
        );
      },
      fallback: () {
        final sorted = [..._samples]
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        return (items: sorted.take(limit).toList(), last: null);
      },
    );
  }
}
