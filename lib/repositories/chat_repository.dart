// lib/repositories/chat_repository.dart
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/chat_models.dart';

class ChatRepository {
  ChatRepository._();
  static final ChatRepository instance = ChatRepository._();

  final _db = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _threads => _db.collection('threads');
  CollectionReference<Map<String, dynamic>> get _bookings => _db.collection('bookings');
  CollectionReference<Map<String, dynamic>> _messages(String threadId) =>
      _threads.doc(threadId).collection('messages');

  // ---------------------------
  // Public helpers
  // ---------------------------

  /// Sorting pair key (order-independent): smaller uid first.
  String pairKeyFor(String a, String b) {
    final x = a.trim();
    final y = b.trim();
    return (x.compareTo(y) <= 0) ? '${x}_$y' : '${y}_$x';
  }

  /// Canonical thread id for a (user, therapist) pair.
  String threadIdForPair(String userId, String therapistId) {
    return 'pair_${pairKeyFor(userId, therapistId)}';
  }

  // ---------------------------
  // Threads
  // ---------------------------

  /// Create or merge a unique thread for a (patient, therapist) pair.
  Future<String> ensureThreadForPair({
    required String userId,
    required String therapistId,
    String? userName,
    String? therapistName,
  }) async {
    final uid = userId.trim();
    final tid = therapistId.trim();
    if (uid.isEmpty || tid.isEmpty) {
      throw ArgumentError('userId and therapistId are required');
    }

    final id = threadIdForPair(uid, tid);
    final ref = _threads.doc(id);
    final now = DateTime.now();
    final snap = await ref.get();

    if (snap.exists) {
      await ref.set({
        'userId': uid,
        'therapistId': tid,
        if (userName != null && userName.trim().isNotEmpty) 'userName': userName.trim(),
        if (therapistName != null && therapistName.trim().isNotEmpty) 'therapistName': therapistName.trim(),
        'members': [uid, tid],
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } else {
      await ref.set({
        'userId': uid,
        'therapistId': tid,
        'userName': userName?.trim() ?? 'Patient',
        'therapistName': therapistName?.trim() ?? 'Therapist',
        'members': [uid, tid],
        'lastMessageText': '',
        'lastMessageAt': Timestamp.fromDate(now),
        'unreadFor': <String>[],
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }
    return id;
  }

  /// Threads for any thread where `uid` is a member (sorted client-side).
  Stream<List<ChatThread>> streamThreadsFor(String uid) {
    final q = _threads.where('members', arrayContains: uid);
    return q.snapshots().map((s) {
      final list = s.docs.map(ChatThread.fromFirestore).toList();
      list.sort((a, b) => b.lastMessageAt.compareTo(a.lastMessageAt));
      return list;
    });
  }

  /// Watch a single thread document.
  Stream<ChatThread?> watchThread(String threadId) {
    return _threads.doc(threadId).snapshots().map((d) {
      if (!d.exists) return null;
      return ChatThread.fromFirestore(d);
    });
  }

  /// Counterparts with ANY booking. Fire-and-forget thread ensures.
  Stream<Set<String>> streamBookedCounterparts({
    required String uid,
    required bool isTherapist,
  }) {
    final bookings = _bookings.where(isTherapist ? 'therapistId' : 'userId', isEqualTo: uid);

    return bookings.snapshots().map((snap) {
      final set = <String>{};
      final futures = <Future<void>>[];

      for (final d in snap.docs) {
        final m = d.data();
        final userId = (m['userId'] as String?)?.trim() ?? '';
        final therapistId = (m['therapistId'] as String?)?.trim() ?? '';
        if (userId.isEmpty || therapistId.isEmpty) continue;

        // add the other side
        final other = isTherapist ? userId : therapistId;
        if (other.isNotEmpty) set.add(other);

        // ensure thread (do NOT block stream)
        futures.add(ensureThreadForPair(
          userId: userId,
          therapistId: therapistId,
          userName: (m['userName'] as String?) ?? 'Patient',
          therapistName: (m['therapistName'] as String?) ?? 'Therapist',
        ));
      }

      // ignore completion, but run it
      Future.microtask(() async {
        try {
          await Future.wait(futures);
        } catch (_) {}
      });

      return set;
    });
  }

  Future<void> backfillAllThreadsForUser({
    required String uid,
    required bool isTherapist,
  }) async {
    final snap = await _bookings
        .where(isTherapist ? 'therapistId' : 'userId', isEqualTo: uid)
        .limit(1000)
        .get();

    final futures = <Future<void>>[];
    for (final d in snap.docs) {
      final m = d.data();
      final userId = (m['userId'] as String?)?.trim() ?? '';
      final therapistId = (m['therapistId'] as String?)?.trim() ?? '';
      if (userId.isEmpty || therapistId.isEmpty) continue;

      futures.add(ensureThreadForPair(
        userId: userId,
        therapistId: therapistId,
        userName: (m['userName'] as String?) ?? 'Patient',
        therapistName: (m['therapistName'] as String?) ?? 'Therapist',
      ));
    }
    await Future.wait(futures);
  }

  // ---------------------------
  // Messaging
  // ---------------------------
  Stream<List<ChatMessage>> streamMessages(String threadId, {int limit = 200}) {
    return _messages(threadId)
        .orderBy('sentAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((s) {
      final list = s.docs.map(ChatMessage.fromFirestore).toList();
      list.sort((a, b) => a.sentAt.compareTo(b.sentAt)); // ascending for UI
      return list;
    });
  }

  Future<void> sendMessage({
    required String threadId,
    required String senderId,
    required String receiverId,
    required String text,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;

    final now = DateTime.now();
    final batch = _db.batch();

    final msgRef = _messages(threadId).doc();
    batch.set(msgRef, {
      'threadId': threadId,
      'senderId': senderId,
      'receiverId': receiverId,
      'text': trimmed,
      'sentAt': Timestamp.fromDate(now),
    });

    final tRef = _threads.doc(threadId);
    batch.set(tRef, {
      'lastMessageText': trimmed,
      'lastMessageAt': Timestamp.fromDate(now),
      'unreadFor': FieldValue.arrayUnion([receiverId]),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    await batch.commit();
  }

  Future<void> markThreadRead({required String threadId, required String uid}) async {
    await _threads.doc(threadId).set({
      'unreadFor': FieldValue.arrayRemove([uid]),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }
}
