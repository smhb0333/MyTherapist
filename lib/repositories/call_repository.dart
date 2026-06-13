// lib/repositories/call_repository.dart
import 'package:cloud_firestore/cloud_firestore.dart';

class CallRepository {
  CallRepository._();
  static final CallRepository instance = CallRepository._();

  final _db = FirebaseFirestore.instance;
  CollectionReference<Map<String, dynamic>> get _calls => _db.collection('calls');

  /// Create a call document in Firestore.
  /// Status lifecycle: ringing → accepted | declined | cancelled → ended | missed
  Future<String> startCall({
    required String threadId,
    required String callerId,
    required String calleeId,
    bool video = false,
    String? callerName,   // NEW
    String? calleeName,   // NEW (optional)
  }) async {
    final cleanedCallerName =
    (callerName ?? '').trim().isEmpty ? null : callerName;
    final cleanedCalleeName =
    (calleeName ?? '').trim().isEmpty ? null : calleeName;

    final doc = await _calls.add({
      'threadId': threadId,
      'callerId': callerId,
      'calleeId': calleeId,
      'callerName': cleanedCallerName, // 👈 stored on the doc
      'calleeName': cleanedCalleeName, // 👈 stored on the doc
      'type': video ? 'video' : 'voice',
      'status': 'ringing', // ringing | accepted | declined | cancelled | ended | missed
      'createdAt': FieldValue.serverTimestamp(),
      'ttlSec': 45, // client-side timeout helper
    });

    return doc.id;
  }

  /// Callee accepts (only valid from 'ringing').
  Future<void> acceptCall(String callId) async {
    final ref = _calls.doc(callId);
    await _db.runTransaction((tx) async {
      final snap = await tx.get(ref);
      if (!snap.exists) return;
      final status = (snap.data()?['status'] as String?) ?? 'ringing';
      if (status == 'ringing') {
        tx.set(
          ref,
          {
            'status': 'accepted',
            'acceptedAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
      }
    });
  }

  /// Callee declines (only valid from 'ringing').
  Future<void> declineCall(String callId) async {
    final ref = _calls.doc(callId);
    await _db.runTransaction((tx) async {
      final snap = await tx.get(ref);
      if (!snap.exists) return;
      final status = (snap.data()?['status'] as String?) ?? 'ringing';
      if (status == 'ringing') {
        tx.set(
          ref,
          {
            'status': 'declined',
            'endedAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
      }
    });
  }

  /// Caller cancels while still ringing (so the callee sees it end).
  Future<void> cancelCall(String callId) async {
    final ref = _calls.doc(callId);
    await _db.runTransaction((tx) async {
      final snap = await tx.get(ref);
      if (!snap.exists) return;
      final status = (snap.data()?['status'] as String?) ?? 'ringing';
      if (status == 'ringing') {
        tx.set(
          ref,
          {
            'status': 'cancelled',
            'endedAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
      }
    });
  }

  /// Either side ends an active call.
  Future<void> endCall(String callId) async {
    final ref = _calls.doc(callId);
    await _db.runTransaction((tx) async {
      final snap = await tx.get(ref);
      if (!snap.exists) return;
      final status = (snap.data()?['status'] as String?) ?? 'ringing';
      if (status != 'ended' && status != 'declined' && status != 'cancelled') {
        tx.set(
          ref,
          {
            'status': 'ended',
            'endedAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
      }
    });
  }

  /// Watch a single call’s doc (fast; doc-level listeners are immediate).
  Stream<Map<String, dynamic>?> watchCall(String callId) {
    return _calls.doc(callId).snapshots().map((d) => d.data());
  }

  /// Best-effort timeout from clients if still ringing beyond ttlSec.
  Future<void> markMissedIfExpired(String callId) async {
    final ref = _calls.doc(callId);
    await _db.runTransaction((tx) async {
      final snap = await tx.get(ref);
      if (!snap.exists) return;
      final m = snap.data()!;
      final status = (m['status'] as String?) ?? 'ringing';
      if (status != 'ringing') return;

      final ts = m['createdAt'];
      final createdAt = ts is Timestamp ? ts.toDate() : DateTime.now();
      final ttlSec = (m['ttlSec'] as num?)?.toInt() ?? 45;

      if (DateTime.now().difference(createdAt).inSeconds >= ttlSec) {
        tx.set(
          ref,
          {
            'status': 'missed',
            'endedAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
      }
    });
  }
}

/// WebRTC/Agora signaling helpers (optional).
extension CallSignaling on CallRepository {
  Future<void> setOffer(String callId, Map<String, dynamic> sdp) async {
    await _calls.doc(callId).set(
      {
        'offer': sdp,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
  }

  Future<void> setAnswer(String callId, Map<String, dynamic> sdp) async {
    await _calls.doc(callId).set(
      {
        'answer': sdp,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
  }

  Future<void> addIceCandidate({
    required String callId,
    required String role, // 'caller' | 'callee'
    required Map<String, dynamic> candidate,
  }) async {
    await _calls.doc(callId).collection('candidates').add({
      'role': role,
      'candidate': candidate,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> candidatesStream({
    required String callId,
    required String fromRole, // listen to the *other* side
  }) {
    return _calls
        .doc(callId)
        .collection('candidates')
        .where('role', isEqualTo: fromRole)
        .orderBy('createdAt')
        .snapshots();
  }

  Future<DocumentSnapshot<Map<String, dynamic>>> fetchCall(String callId) {
    return _calls.doc(callId).get();
  }
}
