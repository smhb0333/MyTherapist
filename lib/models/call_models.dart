class CallSession {
  final String id;
  final String threadId;
  final String callerId;
  final String calleeId;
  final String status; // ringing | accepted | ended | missed
  final DateTime createdAt;
  final DateTime? acceptedAt;
  final DateTime? endedAt;

  // NEW
  final String? callerName;
  final String? calleeName;

  CallSession({
    required this.id,
    required this.threadId,
    required this.callerId,
    required this.calleeId,
    required this.status,
    required this.createdAt,
    this.acceptedAt,
    this.endedAt,
    this.callerName,
    this.calleeName,
  });
}
