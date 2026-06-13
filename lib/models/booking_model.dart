// lib/model/booking_model.dart
import 'package:cloud_firestore/cloud_firestore.dart';

enum BookingStatus { scheduled, rescheduled, completed, cancelled, upcoming }

BookingStatus parseBookingStatus(String? s, {required DateTime startAt}) {
  final v = (s ?? '').toLowerCase();
  switch (v) {
    case 'scheduled':
      return BookingStatus.scheduled;
    case 'rescheduled':
      return BookingStatus.rescheduled;
    case 'completed':
      return BookingStatus.completed;
    case 'cancelled':
      return BookingStatus.cancelled;
    default:
      return startAt.isAfter(DateTime.now()) ? BookingStatus.upcoming : BookingStatus.completed;
  }
}

class BookingModel {
  final String id;

  // parties
  final String? therapistId;      // therapists.uid
  final String? therapistDocId;   // therapists/{docId}
  final String therapistName;

  final String userId;
  final String? userEmail;
  final String userName;

  // session
  final int sessionMinutes;
  final int price;                // major unit
  final int amountCents;          // minor unit
  final String currency;          // USD, PKR...
  final String paymentMethod;     // Credit Card, etc
  final String notes;

  // time
  final DateTime startAt;         // canonical
  final String slotDate;          // YYYY-MM-DD (convenience)
  final String slotTime;          // 10:00 AM (convenience)

  // status
  final BookingStatus status;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? cancelledAt;
  final DateTime? rescheduledAt;
  final String? cancelReason;
  final String? rescheduleReason;

  const BookingModel({
    required this.id,
    required this.therapistId,
    required this.therapistDocId,
    required this.therapistName,
    required this.userId,
    required this.userEmail,
    required this.userName,
    required this.sessionMinutes,
    required this.price,
    required this.amountCents,
    required this.currency,
    required this.paymentMethod,
    required this.notes,
    required this.startAt,
    required this.slotDate,
    required this.slotTime,
    required this.status,
    this.createdAt,
    this.updatedAt,
    this.cancelledAt,
    this.rescheduledAt,
    this.cancelReason,
    this.rescheduleReason,
  });

  Map<String, dynamic> toCreateMap() => {
    'therapistId': therapistId,
    'therapistDocId': therapistDocId,
    'therapistName': therapistName,
    'userId': userId,
    'userEmail': userEmail,
    'userName': userName,
    'status': _statusString(status),
    'sessionMinutes': sessionMinutes,
    'price': price,
    'amountCents': amountCents,
    'currency': currency,
    'paymentMethod': paymentMethod,
    'notes': notes,
    'startAt': Timestamp.fromDate(startAt),
    'slot': {'date': slotDate, 'time': slotTime},
    'date': slotDate,
    'time': slotTime,
    'createdAt': FieldValue.serverTimestamp(),
    'updatedAt': FieldValue.serverTimestamp(),
  };

  Map<String, dynamic> toUpdateForReschedule(DateTime newStartAt, String date, String time, {String? reason}) => {
    'startAt': Timestamp.fromDate(newStartAt),
    'slot': {'date': date, 'time': time},
    'date': date,
    'time': time,
    'status': 'rescheduled',
    if (reason != null && reason.trim().isNotEmpty) 'rescheduleReason': reason.trim(),
    'rescheduledAt': FieldValue.serverTimestamp(),
    'updatedAt': FieldValue.serverTimestamp(),
  };

  Map<String, dynamic> toUpdateForCancel({String? reason}) => {
    'status': 'cancelled',
    if (reason != null && reason.trim().isNotEmpty) 'cancelReason': reason.trim(),
    'cancelledAt': FieldValue.serverTimestamp(),
    'updatedAt': FieldValue.serverTimestamp(),
  };

  factory BookingModel.fromFirestore(String id, Map<String, dynamic> m) {
    DateTime? start;
    final startAt = m['startAt'];
    if (startAt is Timestamp) start = startAt.toDate();
    if (startAt is DateTime) start = startAt;
    if (startAt is String) start = DateTime.tryParse(startAt);
    start ??= _composeFromSlot(m['date'] as String?, m['time'] as String?) ?? DateTime.now();

    final currency = ((m['currency'] as String?) ?? 'USD').toUpperCase();
    final price = _numToInt(m['price']) ?? _numToInt(m['amount']) ?? ((_numToInt(m['amountCents']) ?? 0) ~/ 100);
    final amountCents = _numToInt(m['amountCents']) ?? (price * 100);

    DateTime? ts(dynamic v) => v is Timestamp ? v.toDate() : (v is DateTime ? v : DateTime.tryParse(v?.toString() ?? ''));

    return BookingModel(
      id: id,
      therapistId: (m['therapistId'] as String?)?.trim(),
      therapistDocId: (m['therapistDocId'] as String?)?.trim() ?? (m['therapistEmail'] as String?)?.trim(),
      therapistName: (m['therapistName'] as String?)?.trim() ?? 'Therapist',
      userId: (m['userId'] as String? ?? '').trim(),
      userEmail: (m['userEmail'] as String?)?.trim(),
      userName: (m['userName'] as String?)?.trim() ?? 'Patient',
      sessionMinutes: _numToInt(m['sessionMinutes']) ?? 50,
      price: price,
      amountCents: amountCents,
      currency: currency,
      paymentMethod: (m['paymentMethod'] as String?)?.trim() ?? 'Credit Card',
      notes: (m['notes'] as String?) ?? '',
      startAt: start,
      slotDate: (m['date'] as String?) ?? (m['slot'] is Map ? (m['slot']['date'] as String?) : null) ?? _fmtYmd(start),
      slotTime: (m['time'] as String?) ?? (m['slot'] is Map ? (m['slot']['time'] as String?) : null) ?? _prettyTime(start),
      status: parseBookingStatus(m['status'] as String?, startAt: start),
      createdAt: ts(m['createdAt']),
      updatedAt: ts(m['updatedAt']),
      cancelledAt: ts(m['cancelledAt']),
      rescheduledAt: ts(m['rescheduledAt']),
      cancelReason: (m['cancelReason'] as String?),
      rescheduleReason: (m['rescheduleReason'] as String?),
    );
  }

  Map<String, dynamic> toRoutePayload() => {
    'id': id,
    'therapistId': therapistId,
    'therapistDocId': therapistDocId,
    'therapistName': therapistName,
    'userId': userId,
    'userEmail': userEmail,
    'userName': userName,
    'sessionMinutes': sessionMinutes,
    'price': price,
    'amountCents': amountCents,
    'currency': currency,
    'paymentMethod': paymentMethod,
    'notes': notes,
    'startAt': startAt.toIso8601String(),
    'date': slotDate,
    'time': slotTime,
    'status': _statusString(status),
  };

  // ---- statics/helpers ----
  static String _statusString(BookingStatus s) {
    switch (s) {
      case BookingStatus.scheduled:
        return 'scheduled';
      case BookingStatus.rescheduled:
        return 'rescheduled';
      case BookingStatus.completed:
        return 'completed';
      case BookingStatus.cancelled:
        return 'cancelled';
      case BookingStatus.upcoming:
        return 'upcoming';
    }
  }

  static int? _numToInt(dynamic v) {
    if (v == null) return null;
    if (v is int) return v;
    if (v is double) return v.round();
    if (v is num) return v.toInt();
    return int.tryParse(v.toString());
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
