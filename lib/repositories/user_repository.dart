import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fa;
import 'package:flutter/foundation.dart';

import '../models/user_model.dart';
import '../services/fcm_token_service.dart';

class UserRepository {
  UserRepository._();
  static final UserRepository instance = UserRepository._();

  final fa.FirebaseAuth _auth = fa.FirebaseAuth.instance;
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  /// Fallback data if Firestore is unreachable (NOT const – uses DateTime)
  final List<AppUser> _fallbackUsers = [
    AppUser(
      uid: 'sample-patient-1',
      name: 'Ayesha Khan',
      email: 'ayesha@example.com',
      role: AppUserRole.patient,
      createdAt: DateTime(2024, 6, 1),
      photoUrl: null,
      phone: '+92 300 1234567',
    ),
    AppUser(
      uid: 'sample-therapist-1',
      name: 'Dr. Jordan Blake',
      email: 'jordan@example.com',
      role: AppUserRole.therapist,
      createdAt: DateTime(2024, 1, 1),
      photoUrl: null,
      phone: null,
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
        debugPrint('[UserRepository] Falling back due to error: $e');
      }
      return fallback();
    }
  }

  DateTime _parseDate(dynamic v) {
    if (v == null) return DateTime.now();
    if (v is Timestamp) return v.toDate();
    if (v is DateTime) return v;
    return DateTime.tryParse('$v') ?? DateTime.now();
    // ignore: dead_code
  }

  AppUser _fromUserDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    return AppUser(
      uid: (data['uid'] as String?) ?? '',
      email: (data['email'] as String?) ?? doc.id,
      name: (data['name'] as String?) ?? 'User',
      role: ((data['role'] as String?) == 'therapist')
          ? AppUserRole.therapist
          : AppUserRole.patient,
      createdAt: _parseDate(data['createdAt']),
      photoUrl: data['photoUrl'] as String?,
      phone: data['phone'] as String?,
    );
  }

  // ---------------- Live user ----------------

  Stream<AppUser?> authUserStream() {
    return _auth.authStateChanges().asyncMap((fa.User? u) async {
      if (u == null || u.email == null) return null;
      final emailLower = u.email!.toLowerCase();
      final doc =
      await _db.collection('users').doc(emailLower).get();
      if (doc.exists) return _fromUserDoc(doc);
      // If user doc missing, create a minimal one
      final temp = AppUser(
        uid: u.uid,
        email: emailLower,
        name: u.displayName ?? 'User',
        role: AppUserRole.patient,
        createdAt: u.metadata.creationTime ?? DateTime.now(),
        photoUrl: u.photoURL,
        phone: u.phoneNumber,
      );
      await _db.collection('users').doc(emailLower).set({
        'uid': temp.uid,
        'email': temp.email,
        'name': temp.name,
        'role': 'patient',
        'photoUrl': temp.photoUrl,
        'phone': temp.phone,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      return temp;
    });
  }

  Future<AppUser?> get currentUser async {
    final u = _auth.currentUser;
    if (u == null || u.email == null) return null;
    final doc = await _db.collection('users').doc(u.email!.toLowerCase()).get();
    return doc.exists
        ? _fromUserDoc(doc)
        : AppUser(
      uid: u.uid,
      email: u.email!.toLowerCase(),
      name: u.displayName ?? 'User',
      role: AppUserRole.patient,
      createdAt: u.metadata.creationTime ?? DateTime.now(),
      photoUrl: u.photoURL,
      phone: u.phoneNumber,
    );
  }

  /// Keep for compatibility: resolves by current user email if possible,
  /// otherwise queries by uid field.
  Future<AppUser> getUserById(String uid) async {
    return _tryOrFallback<AppUser>(
      run: () async {
        final cu = _auth.currentUser;
        if (cu?.uid == uid && cu?.email != null) {
          final doc = await _db
              .collection('users')
              .doc(cu!.email!.toLowerCase())
              .get();
          if (doc.exists) return _fromUserDoc(doc);
        }
        final q = await _db
            .collection('users')
            .where('uid', isEqualTo: uid)
            .limit(1)
            .get();
        if (q.docs.isNotEmpty) return _fromUserDoc(q.docs.first);
        // not found → minimal
        return AppUser(
          uid: uid,
          email: '',
          name: 'User',
          role: AppUserRole.patient,
          createdAt: DateTime.now(),
        );
      },
      fallback: () => _fallbackUsers.firstWhere(
            (e) => e.uid == uid,
        orElse: () => AppUser(
          uid: uid,
          name: 'Guest',
          email: '',
          role: AppUserRole.patient,
          createdAt: DateTime.now(),
        ),
      ),
    );
  }

  Future<void> upsertUser(AppUser user) async {
    final emailLower = user.email.toLowerCase();
    await _tryOrFallback<void>(
      run: () => _db.collection('users').doc(emailLower).set({
        'uid': user.uid,
        'email': emailLower,
        'name': user.name,
        'role': user.role == AppUserRole.therapist ? 'therapist' : 'patient',
        'photoUrl': user.photoUrl,
        'phone': user.phone,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)),
      fallback: () {
        final i = _fallbackUsers.indexWhere((u) => u.uid == user.uid);
        if (i == -1) {
          _fallbackUsers.add(user);
        } else {
          _fallbackUsers[i] = user;
        }
      },
    );
  }

  // ---------------- AUTH FLOWS ----------------

  Future<AppUser> signUpWithEmail({
    required String name,
    required String email,
    required String password,
    required AppUserRole role,
  }) async {
    return _tryOrFallback<AppUser>(
      run: () async {
        final cred = await _auth.createUserWithEmailAndPassword(
          email: email.trim(),
          password: password,
        );
        await cred.user!.updateDisplayName(name.trim());

        final emailLower = email.trim().toLowerCase();

        // Create/merge the base user doc (emailLower as docId)
        await _db.collection('users').doc(emailLower).set({
          'uid': cred.user!.uid,
          'email': emailLower,
          'name': name.trim(),
          'role': role == AppUserRole.therapist ? 'therapist' : 'patient',
          'photoUrl': cred.user!.photoURL,
          'phone': cred.user!.phoneNumber,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));

        // Save FCM token as TOP-LEVEL FIELDS on the same doc
        await FcmTokenService.syncForUserFlat(emailLower: emailLower);

        try {
          await cred.user!.sendEmailVerification();
        } catch (_) {}

        return AppUser(
          uid: cred.user!.uid,
          name: name.trim(),
          email: emailLower,
          role: role,
          createdAt: DateTime.now(),
          photoUrl: cred.user!.photoURL,
          phone: cred.user!.phoneNumber,
        );
      },
      fallback: () {
        final fake = AppUser(
          uid: 'local-${DateTime.now().millisecondsSinceEpoch}',
          name: name,
          email: email,
          role: role,
          createdAt: DateTime.now(),
        );
        _fallbackUsers.add(fake);
        return fake;
      },
    );
  }

  Future<AppUser> signInWithEmail({
    required String email,
    required String password,
  }) async {
    return _tryOrFallback<AppUser>(
      run: () async {
        final cred = await _auth.signInWithEmailAndPassword(
          email: email.trim(),
          password: password,
        );
        final emailLower = (cred.user!.email ?? email).toLowerCase();

        // Ensure FCM token is stored on sign-in as well
        await FcmTokenService.syncForUserFlat(emailLower: emailLower);

        final doc = await _db.collection('users').doc(emailLower).get();
        if (doc.exists) return _fromUserDoc(doc);

        // If user doc missing, create minimal
        final temp = AppUser(
          uid: cred.user!.uid,
          email: emailLower,
          name: cred.user!.displayName ?? 'User',
          role: AppUserRole.patient,
          createdAt: cred.user!.metadata.creationTime ?? DateTime.now(),
          photoUrl: cred.user!.photoURL,
          phone: cred.user!.phoneNumber,
        );
        await _db.collection('users').doc(emailLower).set({
          'uid': temp.uid,
          'email': temp.email,
          'name': temp.name,
          'role': 'patient',
          'photoUrl': temp.photoUrl,
          'phone': temp.phone,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));

        // And make sure FCM fields exist:
        await FcmTokenService.syncForUserFlat(emailLower: emailLower);

        return temp;
      },
      fallback: () {
        return _fallbackUsers.firstWhere(
              (u) => u.email.toLowerCase() == email.toLowerCase(),
          orElse: () => AppUser(
            uid: 'local-${DateTime.now().millisecondsSinceEpoch}',
            name: 'Guest',
            email: email,
            role: AppUserRole.patient,
            createdAt: DateTime.now(),
          ),
        );
      },
    );
  }

  Future<void> signOut() async {
    await _tryOrFallback<void>(
      run: () => _auth.signOut(),
      fallback: () {},
    );
  }
}
