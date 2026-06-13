// lib/repositories/booking_repository.dart
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/booking_model.dart';
import '../repositories/chat_repository.dart';

class BookingRepository {
  BookingRepository._();
  static final BookingRepository instance = BookingRepository._();

  final _db = FirebaseFirestore.instance;
  final _auth = FirebaseAuth.instance;

  CollectionReference<Map<String, dynamic>> get _bookings =>
      _db.collection('bookings');
  CollectionReference<Map<String, dynamic>> get _therapists =>
      _db.collection('therapists');
  CollectionReference<Map<String, dynamic>> get _notifications =>
      _db.collection('notifications');

  // Status buckets used in queries/filters
  static const List<String> _kUpcomingStatuses = [
    'scheduled',
    'rescheduled',
    'upcoming'
  ];
  static const List<String> _kPastStatuses = ['completed', 'cancelled'];

  // ---------------------------------------------------------------------------
  // CREATE (new) – infers signed-in user
  // ---------------------------------------------------------------------------
  Future<BookingModel> create({
    required String therapistId, // therapists.uid
    String? therapistDocId, // therapists/{docId}
    required String therapistName,
    required DateTime startAt,
    required int price,
    String currency = 'USD',
    int sessionMinutes = 50,
    String paymentMethod = 'Credit Card',
    String notes = '',
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('User must be signed in to create a booking.');
    }
    return _createInternal(
      user: user,
      therapistId: therapistId,
      therapistDocId: therapistDocId,
      therapistName: therapistName,
      startAt: startAt,
      price: price,
      currency: currency,
      sessionMinutes: sessionMinutes,
      paymentMethod: paymentMethod,
      notes: notes,
    );
  }

  // ---------------------------------------------------------------------------
  // CREATE (legacy) – keeps old callers working
  // ---------------------------------------------------------------------------
  Future<BookingModel> createBooking({
    required String? therapistUid,
    required String? therapistDocId,
    required String therapistName,
    required User user,
    required DateTime startAt,
    required int sessionMinutes,
    required int price,
    required String currency,
    required String paymentMethod,
    String notes = '',
  }) async {
    return _createInternal(
      user: user,
      therapistId: (therapistUid ?? '').trim(),
      therapistDocId: therapistDocId?.trim(),
      therapistName: therapistName,
      startAt: startAt,
      price: price,
      currency: currency,
      sessionMinutes: sessionMinutes,
      paymentMethod: paymentMethod,
      notes: notes,
    );
  }

  Future<BookingModel> _createInternal({
    required User user,
    required String therapistId,
    String? therapistDocId,
    required String therapistName,
    required DateTime startAt,
    required int price,
    required String currency,
    required int sessionMinutes,
    required String paymentMethod,
    required String notes,
  }) async {
    final date = _fmtYmd(startAt);
    final time = _prettyTime(startAt);

    final payload = {
      'therapistId': therapistId,
      'therapistDocId': therapistDocId,
      'therapistName': therapistName,
      'userId': user.uid,
      'userEmail': user.email,
      'userName': user.displayName ??
          (user.email != null ? user.email!.split('@').first : 'Patient'),
      'status': 'scheduled',
      'sessionMinutes': sessionMinutes,
      'price': price,
      'amountCents': price * 100,
      'currency': currency.toUpperCase(),
      'paymentMethod': paymentMethod,
      'notes': notes.trim(),
      'startAt': Timestamp.fromDate(startAt),
      'slot': {'date': date, 'time': time},
      'date': date,
      'time': time,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };

    final doc = await _bookings.add(payload);

    // Immediately backfill/create a canonical chat thread for this pair.
    // Do this non-blocking to keep booking fast.
    unawaited(ChatRepository.instance.ensureThreadForPair(
      userId: user.uid,
      therapistId: therapistId,
      userName: (payload['userName'] as String?) ?? 'Patient',
      therapistName: therapistName,
    ));

    _safeNotify(
      recipientId: therapistId,
      type: 'booking',
      bookingId: doc.id,
      message: 'New booking from ${payload['userName']} on $date at $time',
    );

    return BookingModel.fromFirestore(doc.id, {
      ...payload,
      'startAt': startAt.toIso8601String(),
    });
  }

  // ---------------------------------------------------------------------------
  // READ
  // ---------------------------------------------------------------------------
  Future<BookingModel?> getById(String id) async {
    final snap = await _bookings.doc(id).get();
    if (!snap.exists) return null;
    return BookingModel.fromFirestore(snap.id, snap.data() ?? {});
  }

  // ---------------------------------------------------------------------------
  // LISTS (index-first; truly index-free fallbacks)
  // ---------------------------------------------------------------------------
  Future<List<BookingModel>> listUpcoming({
    required String uid,
    required bool isTherapist,
    int limit = 50,
  }) async {
    final now = DateTime.now();
    try {
      final q = _bookings
          .where(isTherapist ? 'therapistId' : 'userId', isEqualTo: uid)
          .where('status', whereIn: _kUpcomingStatuses)
          .where('startAt', isGreaterThanOrEqualTo: Timestamp.fromDate(now))
          .orderBy('startAt') // composite index required (ideal path)
          .limit(limit);
      final snap = await q.get();
      return [
        for (final d in snap.docs) BookingModel.fromFirestore(d.id, d.data())
      ];
    } on FirebaseException {
      // TRUE no-index fallback: equality-only query, filter client-side.
      final list =
      await _listForUserNoIndex(uid: uid, isTherapist: isTherapist);
      final out = list.where((m) {
        final s = m.status;
        final isUpcomingStatus =
            s != BookingStatus.cancelled && s != BookingStatus.completed;
        return isUpcomingStatus &&
            (m.startAt.isAfter(now) || m.startAt.isAtSameMomentAs(now));
      }).toList()
        ..sort((a, b) => a.startAt.compareTo(b.startAt)); // ASC
      return out.take(limit).toList();
    }
  }

  Future<List<BookingModel>> listPast({
    required String uid,
    required bool isTherapist,
    int limit = 50,
  }) async {
    final now = DateTime.now();
    try {
      final base =
      _bookings.where(isTherapist ? 'therapistId' : 'userId', isEqualTo: uid);

      // Two parallel queries to cover both time- and status-based "past"
      final fA = base
          .where('startAt', isLessThan: Timestamp.fromDate(now))
          .orderBy('startAt', descending: true) // composite index required
          .limit(limit)
          .get();

      final fB = base
          .where('status', whereIn: _kPastStatuses)
          .orderBy('updatedAt', descending: true) // composite index required
          .limit(limit)
          .get();

      final results = await Future.wait([fA, fB]);

      // Merge & dedupe
      final byId = <String, BookingModel>{};
      for (final s in results) {
        for (final d in s.docs) {
          byId[d.id] = BookingModel.fromFirestore(d.id, d.data());
        }
      }

      final list = byId.values.toList()
        ..sort((a, b) => b.startAt.compareTo(a.startAt)); // DESC
      return list.take(limit).toList();
    } on FirebaseException {
      // TRUE no-index fallback
      final list =
      await _listForUserNoIndex(uid: uid, isTherapist: isTherapist);
      final out = list.where((m) {
        final isPastByTime = m.startAt.isBefore(now);
        final isPastByStatus =
            m.status == BookingStatus.cancelled ||
                m.status == BookingStatus.completed;
        return isPastByTime || isPastByStatus;
      }).toList()
        ..sort((a, b) => b.startAt.compareTo(a.startAt));
      return out.take(limit).toList();
    }
  }

  Future<List<BookingModel>> _listForUserNoIndex({
    required String uid,
    required bool isTherapist,
    int cap = 500, // safety cap
  }) async {
    final snap = await _bookings
        .where(isTherapist ? 'therapistId' : 'userId', isEqualTo: uid)
        .limit(cap)
        .get();
    return [
      for (final d in snap.docs) BookingModel.fromFirestore(d.id, d.data())
    ];
  }

  // ---------------------------------------------------------------------------
  // STREAMS (index-free versions: equality-only, filter client-side)
  // ---------------------------------------------------------------------------
  Stream<List<BookingModel>> watchUpcoming({
    required String uid,
    required bool isTherapist,
  }) {
    final q =
    _bookings.where(isTherapist ? 'therapistId' : 'userId', isEqualTo: uid);
    return q.snapshots().map((s) {
      final now = DateTime.now();
      final list = [
        for (final d in s.docs) BookingModel.fromFirestore(d.id, d.data())
      ];
      list.retainWhere((m) =>
      (m.status != BookingStatus.cancelled &&
          m.status != BookingStatus.completed) &&
          (m.startAt.isAfter(now) || m.startAt.isAtSameMomentAs(now)));
      list.sort((a, b) => a.startAt.compareTo(b.startAt));
      return list;
    });
  }

  Stream<List<BookingModel>> watchPast({
    required String uid,
    required bool isTherapist,
  }) {
    final q =
    _bookings.where(isTherapist ? 'therapistId' : 'userId', isEqualTo: uid);
    return q.snapshots().map((s) {
      final now = DateTime.now();
      final list = [
        for (final d in s.docs) BookingModel.fromFirestore(d.id, d.data())
      ];
      list.retainWhere((m) =>
      m.startAt.isBefore(now) ||
          m.status == BookingStatus.cancelled ||
          m.status == BookingStatus.completed);
      list.sort((a, b) => b.startAt.compareTo(a.startAt));
      return list;
    });
  }

  // ---------------------------------------------------------------------------
  // UPDATE
  // ---------------------------------------------------------------------------
  Future<BookingModel> reschedule({
    required String bookingId,
    required DateTime newStartAt,
    String? reason,
  }) async {
    final date = _fmtYmd(newStartAt);
    final time = _prettyTime(newStartAt);

    final ref = _bookings.doc(bookingId);

    // Read once for notifications
    final current = (await ref.get()).data();

    await ref.set({
      'startAt': Timestamp.fromDate(newStartAt),
      'slot': {'date': date, 'time': time},
      'date': date,
      'time': time,
      'status': 'rescheduled',
      if (reason != null && reason.trim().isNotEmpty)
        'rescheduleReason': reason.trim(),
      'rescheduledAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    // notify both parties (best-effort)
    final therapistId = (current?['therapistId'] as String?) ?? '';
    final userId = (current?['userId'] as String?) ?? '';
    _safeNotify(
      recipientId: therapistId,
      type: 'booking_rescheduled',
      bookingId: bookingId,
      message: 'Booking rescheduled to $date at $time',
    );
    _safeNotify(
      recipientId: userId,
      type: 'booking_rescheduled',
      bookingId: bookingId,
      message: 'Your booking was rescheduled to $date at $time',
    );

    final fresh = await ref.get();
    return BookingModel.fromFirestore(fresh.id, fresh.data() ?? {});
  }

  Future<void> cancel({
    required String bookingId,
    String? reason,
  }) async {
    final ref = _bookings.doc(bookingId);
    final current = (await ref.get()).data();

    await ref.set({
      'status': 'cancelled',
      if (reason != null && reason.trim().isNotEmpty)
        'cancelReason': reason.trim(),
      'cancelledAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    final therapistId = (current?['therapistId'] as String?) ?? '';
    final userId = (current?['userId'] as String?) ?? '';
    _safeNotify(
      recipientId: therapistId,
      type: 'booking_cancelled',
      bookingId: bookingId,
      message:
      'A booking was cancelled${reason != null && reason.isNotEmpty ? ' — $reason' : ''}.',
    );
    _safeNotify(
      recipientId: userId,
      type: 'booking_cancelled',
      bookingId: bookingId,
      message:
      'Your booking was cancelled${reason != null && reason.isNotEmpty ? ' — $reason' : ''}.',
    );
  }

  // ---------------------------------------------------------------------------
  // Therapist helpers (used by booking screens)
  // ---------------------------------------------------------------------------
  Future<Map<String, dynamic>?> getTherapistByIdOrUid(String idOrUid) async {
    final tryDoc = await _therapists.doc(idOrUid).get();
    if (tryDoc.exists) return {'__docId': tryDoc.id, ...?tryDoc.data()};
    final q =
    await _therapists.where('uid', isEqualTo: idOrUid).limit(1).get();
    if (q.docs.isNotEmpty) {
      final d = q.docs.first;
      return {'__docId': d.id, ...d.data()};
    }
    return null;
  }

  Future<List<DateTime>> therapistAvailabilityFromDoc(
      Map<String, dynamic> t) async {
    final raw = t['availableSlots'];
    final out = <DateTime>[];
    if (raw is List) {
      for (final s in raw) {
        if (s is String) {
          final dt = DateTime.tryParse(s);
          if (dt != null) out.add(dt);
        } else if (s is Map) {
          final iso = (s['iso'] as String?) ?? (s['datetime'] as String?);
          final byPair = (s['day'] as String?) ?? (s['date'] as String?);
          final time = s['time'] as String?;
          DateTime? dt;
          if (iso != null) dt = DateTime.tryParse(iso);
          dt ??= _composeFromSlot(byPair, time);
          if (dt != null) out.add(dt);
        }
      }
    }
    final now = DateTime.now();
    out.removeWhere((d) => !d.isAfter(now));
    out.sort();
    return out;
  }

  // ---------------------------------------------------------------------------
  // Utilities
  // ---------------------------------------------------------------------------
  void _safeNotify({
    required String recipientId,
    required String type,
    required String bookingId,
    required String message,
  }) {
    if (recipientId.isEmpty) return;
    try {
      _notifications.add({
        'recipientId': recipientId,
        'type': type,
        'bookingId': bookingId,
        'message': message,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {/* ignore */}
  }

  static String _fmtYmd(DateTime d) {
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year}-$m-$day';
  }

  static String _prettyTime(DateTime d) {
    final h = d.hour;
    final m = d.minute.toString().padLeft(2, '0');
    final ap = h < 12 ? 'AM' : 'PM';
    final hh = (h % 12 == 0) ? 12 : (h % 12);
    return '$hh:$m $ap';
  }

  static DateTime? _composeFromSlot(String? date, String? time) {
    if (date == null || time == null) return null;
    try {
      final parts = time.split(' ');
      final hm = parts.first.split(':');
      final am = parts.length < 2 ? true : parts[1].toUpperCase() == 'AM';
      int h = int.tryParse(hm[0]) ?? 0;
      final m = int.tryParse(hm[1]) ?? 0;
      h = (h % 12) + (am ? 0 : 12);
      final d = DateTime.parse(date); // expecting YYYY-MM-DD
      return DateTime(d.year, d.month, d.day, h, m);
    } catch (_) {
      return null;
    }
  }
}
