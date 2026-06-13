import 'package:cloud_firestore/cloud_firestore.dart';

class ChatThread {
  final String id;
  final String userId;
  final String therapistId;
  final String userName;
  final String therapistName;
  final DateTime lastMessageAt;
  final String lastMessageText;
  final Set<String> unreadFor;

  const ChatThread({
    required this.id,
    required this.userId,
    required this.therapistId,
    required this.userName,
    required this.therapistName,
    required this.lastMessageAt,
    required this.lastMessageText,
    required this.unreadFor,
  });

  factory ChatThread.fromFirestore(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const <String, dynamic>{};

    DateTime _asTs(dynamic v) {
      if (v is Timestamp) return v.toDate();
      if (v is DateTime) return v;
      final p = DateTime.tryParse(v?.toString() ?? '');
      return p ?? DateTime.fromMillisecondsSinceEpoch(0);
    }

    final unread = <String>{
      ...((m['unreadFor'] as List?)?.whereType<String>() ?? const Iterable<String>.empty()),
    };

    return ChatThread(
      id: d.id,
      userId: (m['userId'] as String?)?.trim() ?? '',
      therapistId: (m['therapistId'] as String?)?.trim() ?? '',
      userName: (m['userName'] as String?)?.trim() ?? 'Patient',
      therapistName: (m['therapistName'] as String?)?.trim() ?? 'Therapist',
      lastMessageAt: _asTs(m['lastMessageAt']),
      lastMessageText: (m['lastMessageText'] as String?) ?? '',
      unreadFor: unread,
    );
  }
}

class ChatMessage {
  final String id;
  final String threadId;
  final String senderId;
  final String receiverId;
  final String text;
  final DateTime sentAt;

  const ChatMessage({
    required this.id,
    required this.threadId,
    required this.senderId,
    required this.receiverId,
    required this.text,
    required this.sentAt,
  });

  factory ChatMessage.fromFirestore(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const <String, dynamic>{};
    DateTime _asTs(dynamic v) {
      if (v is Timestamp) return v.toDate();
      if (v is DateTime) return v;
      final p = DateTime.tryParse(v?.toString() ?? '');
      return p ?? DateTime.now();
    }

    return ChatMessage(
      id: d.id,
      threadId: (m['threadId'] as String?) ?? '',
      senderId: (m['senderId'] as String?) ?? '',
      receiverId: (m['receiverId'] as String?) ?? '',
      text: (m['text'] as String?) ?? '',
      sentAt: _asTs(m['sentAt']),
    );
  }
}

/// Simple call session model (for UI screens).
class CallSession {
  final String id;
  final String threadId;
  final String callerId;
  final String calleeId;
  final String status; // ringing | accepted | ended | missed | declined
  final DateTime createdAt;
  final DateTime? acceptedAt;
  final DateTime? endedAt;

  CallSession({
    required this.id,
    required this.threadId,
    required this.callerId,
    required this.calleeId,
    required this.status,
    required this.createdAt,
    this.acceptedAt,
    this.endedAt,
  });
}
