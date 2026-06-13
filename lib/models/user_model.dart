// lib/models/user_model.dart
import 'package:cloud_firestore/cloud_firestore.dart';

enum AppUserRole { patient, therapist }

AppUserRole roleFromString(String? v) {
  switch ((v ?? '').toLowerCase()) {
    case 'therapist':
      return AppUserRole.therapist;
    default:
      return AppUserRole.patient;
  }
}

String roleToString(AppUserRole r) =>
    r == AppUserRole.therapist ? 'therapist' : 'patient';

class AppUser {
  final String uid;
  final String name;
  final String email;
  final String? photoUrl;
  final AppUserRole role;
  final DateTime createdAt;
  final String? phone;

  const AppUser({
    required this.uid,
    required this.name,
    required this.email,
    required this.role,
    required this.createdAt,
    this.photoUrl,
    this.phone,
  });

  AppUser copyWith({
    String? name,
    String? email,
    String? photoUrl,
    AppUserRole? role,
    DateTime? createdAt,
    String? phone,
  }) {
    return AppUser(
      uid: uid,
      name: name ?? this.name,
      email: email ?? this.email,
      role: role ?? this.role,
      createdAt: createdAt ?? this.createdAt,
      photoUrl: photoUrl ?? this.photoUrl,
      phone: phone ?? this.phone,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      'name': name,
      'email': email,
      'photoUrl': photoUrl,
      'role': roleToString(role),
      'createdAt': Timestamp.fromDate(createdAt),
      'phone': phone,
    };
  }

  factory AppUser.fromMap(Map<String, dynamic> map) {
    return AppUser(
      uid: map['uid'] as String,
      name: (map['name'] as String?)?.trim() ?? '',
      email: (map['email'] as String?)?.trim() ?? '',
      photoUrl: map['photoUrl'] as String?,
      role: roleFromString(map['role'] as String?),
      createdAt: (map['createdAt'] is Timestamp)
          ? (map['createdAt'] as Timestamp).toDate()
          : DateTime.tryParse('${map['createdAt']}') ?? DateTime.now(),
      phone: map['phone'] as String?,
    );
  }

  factory AppUser.fromSnapshot(DocumentSnapshot<Map<String, dynamic>> snap) {
    final data = snap.data() ?? {};
    return AppUser.fromMap({...data, 'uid': snap.id});
  }
}
