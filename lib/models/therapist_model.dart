import 'package:cloud_firestore/cloud_firestore.dart';

class Therapist {
  // Identity
  final String uid;           // Firebase Auth UID (or custom id). Often == doc id.
  final String? docId;        // Optional Firestore doc id (if different from uid).

  // Profile
  final String name;
  final String title;
  final String bio;
  final String? avatar;       // initials or URL
  final String? photoUrl;     // explicit URL alt to `avatar`

  // Credentials
  final bool licenseVerified;
  final String? licenseNumber;  // or license string

  // Professional
  final int experienceYears;
  final List<String> specialties;
  final List<String> modalities;   // NEW
  final List<String> education;    // NEW
  final List<String> languages;
  final bool telehealth;
  final bool inPerson;

  // Pricing / session
  final int price;               // canonical price in major units (e.g., 50 = $50)
  final String currency;         // 'USD' | 'PKR' | 'EUR' | ...
  final int sessionMinutes;      // 30/45/50/60

  // Listing metrics
  final double rating;
  final int reviewsCount;

  // Media / misc
  final String? introVideoUrl;   // NEW
  final List<dynamic> availableSlots; // NEW (strings or map {day,time})

  // System
  final DateTime updatedAt;

  const Therapist({
    required this.uid,
    this.docId,
    required this.name,
    required this.title,
    required this.bio,
    required this.price,
    required this.currency,
    required this.sessionMinutes,
    required this.experienceYears,
    required this.specialties,
    required this.languages,
    required this.telehealth,
    required this.inPerson,
    required this.rating,
    required this.reviewsCount,
    required this.updatedAt,
    this.avatar,
    this.photoUrl,
    this.licenseVerified = false,
    this.licenseNumber,
    this.modalities = const [],
    this.education = const [],
    this.introVideoUrl,
    this.availableSlots = const [],
  });

  Therapist copyWith({
    String? name,
    String? title,
    String? bio,
    int? price,
    String? currency,
    int? sessionMinutes,
    int? experienceYears,
    List<String>? specialties,
    List<String>? languages,
    bool? telehealth,
    bool? inPerson,
    double? rating,
    int? reviewsCount,
    String? avatar,
    String? photoUrl,
    bool? licenseVerified,
    String? licenseNumber,
    List<String>? modalities,
    List<String>? education,
    String? introVideoUrl,
    List<dynamic>? availableSlots,
    DateTime? updatedAt,
    String? docId,
  }) {
    return Therapist(
      uid: uid,
      docId: docId ?? this.docId,
      name: name ?? this.name,
      title: title ?? this.title,
      bio: bio ?? this.bio,
      price: price ?? this.price,
      currency: currency ?? this.currency,
      sessionMinutes: sessionMinutes ?? this.sessionMinutes,
      experienceYears: experienceYears ?? this.experienceYears,
      specialties: specialties ?? this.specialties,
      languages: languages ?? this.languages,
      telehealth: telehealth ?? this.telehealth,
      inPerson: inPerson ?? this.inPerson,
      rating: rating ?? this.rating,
      reviewsCount: reviewsCount ?? this.reviewsCount,
      avatar: avatar ?? this.avatar,
      photoUrl: photoUrl ?? this.photoUrl,
      licenseVerified: licenseVerified ?? this.licenseVerified,
      licenseNumber: licenseNumber ?? this.licenseNumber,
      modalities: modalities ?? this.modalities,
      education: education ?? this.education,
      introVideoUrl: introVideoUrl ?? this.introVideoUrl,
      availableSlots: availableSlots ?? this.availableSlots,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Use this when writing to Firestore.
  /// Writes both old & new field names so existing pages keep working.
  Map<String, dynamic> toMap() {
    final nameLower = name.toLowerCase().trim();
    return {
      // identity
      'uid': uid,
      if (docId != null) '__docId': docId,

      // profile
      'name': name,
      'nameLower': nameLower, // for prefix search
      'title': title,
      'bio': bio,
      'avatar': avatar,
      'photoUrl': photoUrl,

      // credentials
      'licenseVerified': licenseVerified,
      if (licenseNumber != null && licenseNumber!.isNotEmpty) 'licenseNumber': licenseNumber,

      // professional
      'experienceYears': experienceYears,
      'specialties': specialties,
      'modalities': modalities,
      'education': education,
      'languages': languages,
      'telehealth': telehealth,
      'inPerson': inPerson,

      // pricing
      'pricePerSession': price, // preferred name used around the app
      'price': price,           // keep alias for compatibility
      'currency': currency,
      'sessionMinutes': sessionMinutes,

      // metrics
      'rating': rating,
      'reviews': reviewsCount,       // alias for legacy readers
      'reviewsCount': reviewsCount,  // canonical internal

      // media
      'introVideoUrl': introVideoUrl,
      'availableSlots': availableSlots,

      // system
      'updatedAt': Timestamp.fromDate(updatedAt),
    };
  }

  /// Accepts both old and new keys safely.
  factory Therapist.fromMap(Map<String, dynamic> map, {String? docId}) {
    // Price normalization:
    // prefer pricePerSession -> price -> amount -> amountCents/100
    int _readPrice(dynamic v) {
      if (v is num) return v.toInt();
      return 50;
    }

    int priceMajor = 50;
    if (map['pricePerSession'] != null) {
      priceMajor = _readPrice(map['pricePerSession']);
    } else if (map['price'] != null) {
      priceMajor = _readPrice(map['price']);
    } else if (map['amount'] != null) {
      priceMajor = _readPrice(map['amount']);
    } else if (map['amountCents'] != null && map['amountCents'] is num) {
      priceMajor = ((map['amountCents'] as num) / 100).round();
    }

    // Reviews normalization
    final reviews = (map['reviewsCount'] as num?)?.toInt() ??
        (map['reviews'] as num?)?.toInt() ??
        0;

    // Rating normalization
    final rating = (map['rating'] as num?)?.toDouble() ?? 0.0;

    // UpdatedAt normalization
    final updatedAt = (map['updatedAt'] is Timestamp)
        ? (map['updatedAt'] as Timestamp).toDate()
        : DateTime.tryParse('${map['updatedAt']}') ?? DateTime.now();

    return Therapist(
      uid: (map['uid'] as String?)?.trim() ?? (docId ?? ''),
      docId: docId ?? map['__docId'] as String?,
      name: (map['name'] as String?)?.trim() ?? '',
      title: (map['title'] as String?)?.trim() ??
          (map['specialty'] as String?)?.trim() ??
          '',
      bio: (map['bio'] as String?)?.trim() ?? '',
      avatar: map['avatar'] as String?,
      photoUrl: map['photoUrl'] as String?,
      licenseVerified: map['licenseVerified'] == true,
      licenseNumber: (map['licenseNumber'] as String?) ??
          (map['license'] as String?),
      experienceYears: (map['experienceYears'] as num?)?.toInt() ?? 0,
      specialties: (map['specialties'] as List?)
          ?.map((e) => '$e'.trim())
          .where((e) => e.isNotEmpty)
          .toList() ??
          const [],
      modalities: (map['modalities'] as List?)
          ?.map((e) => '$e'.trim())
          .where((e) => e.isNotEmpty)
          .toList() ??
          const [],
      education: (map['education'] as List?)
          ?.map((e) => '$e'.trim())
          .where((e) => e.isNotEmpty)
          .toList() ??
          const [],
      languages: (map['languages'] as List?)
          ?.map((e) => '$e'.trim())
          .where((e) => e.isNotEmpty)
          .toList() ??
          const [],
      telehealth: map['telehealth'] as bool? ?? true,
      inPerson: map['inPerson'] as bool? ?? false,
      price: priceMajor,
      currency: ((map['currency'] as String?) ?? 'USD').toUpperCase(),
      sessionMinutes: (map['sessionMinutes'] as num?)?.toInt() ?? 50,
      rating: rating,
      reviewsCount: reviews,
      introVideoUrl: (map['introVideoUrl'] as String?) ??
          (map['videoUrl'] as String?) ??
          (map['introVideo'] as String?),
      availableSlots: (map['availableSlots'] is List)
          ? List<dynamic>.from(map['availableSlots'] as List)
          : const [],
      updatedAt: updatedAt,
    );
  }

  factory Therapist.fromSnapshot(DocumentSnapshot<Map<String, dynamic>> snap) {
    final data = snap.data() ?? {};
    return Therapist.fromMap(
      {...data, 'uid': data['uid'] ?? snap.id},
      docId: snap.id,
    );
  }
}
