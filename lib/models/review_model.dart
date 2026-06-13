// lib/models/review_model.dart
import 'package:cloud_firestore/cloud_firestore.dart';

class ReviewModel {
  final String id;
  final String therapistUid;
  final String? therapistDocId;

  final String userId;
  final String? userEmail;
  final String authorName;

  final int rating;         // 1..5
  final String text;        // free text
  final DateTime? createdAt;

  ReviewModel({
    required this.id,
    required this.therapistUid,
    this.therapistDocId,
    required this.userId,
    required this.userEmail,
    required this.authorName,
    required this.rating,
    required this.text,
    required this.createdAt,
  });

  factory ReviewModel.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final m = doc.data() ?? {};
    return ReviewModel(
      id: doc.id,
      therapistUid: (m['therapistId'] as String?) ?? (m['therapistUid'] as String?) ?? '',
      therapistDocId: m['therapistDocId'] as String?,
      userId: (m['userId'] as String?) ?? (m['authorId'] as String?) ?? '',
      userEmail: (m['userEmail'] as String?) ?? (m['authorEmail'] as String?),
      authorName: (m['userName'] as String?) ??
          (m['authorName'] as String?) ??
          (m['author_name'] as String?) ??
          'Patient',
      rating: ((m['rating'] as num?) ?? 0).toInt().clamp(0, 5),
      text: (m['text'] as String?) ?? (m['review'] as String?) ?? '',
      createdAt: (m['createdAt'] is Timestamp)
          ? (m['createdAt'] as Timestamp).toDate()
          : (m['createdAt'] is String
          ? DateTime.tryParse(m['createdAt'] as String)
          : null),
    );
  }

  Map<String, dynamic> toMapForCreate() {
    return {
      'therapistId': therapistUid,
      'therapistDocId': therapistDocId,
      // keep both user* and author* keys for compatibility
      'userId': userId,
      'userEmail': userEmail,
      'userName': authorName,
      'authorId': userId,
      'authorEmail': userEmail,
      'authorName': authorName,
      'rating': rating,
      'text': text,
      'createdAt': FieldValue.serverTimestamp(),
    };
  }
}
