import 'package:flutter/material.dart';

import '../../repositories/user_repository.dart';
import '../../models/user_model.dart';
import '../../models/booking_model.dart';
import '../../repositories/booking_repository.dart';

class BookingHistoryScreen extends StatefulWidget {
  const BookingHistoryScreen({super.key});

  @override
  State<BookingHistoryScreen> createState() => _BookingHistoryScreenState();
}

class _BookingHistoryScreenState extends State<BookingHistoryScreen> {
  bool _loading = true;
  String? _error;

  AppUser? _me;
  bool get _isTherapist => _me?.role == AppUserRole.therapist;

  List<BookingModel> _upcoming = const [];
  List<BookingModel> _past = const [];

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final u = await UserRepository.instance.currentUser;
      if (!mounted) return;

      if (u == null || u.email.isEmpty) {
        Navigator.of(context).pushNamedAndRemoveUntil('/login', (_) => false);
        return;
      }
      _me = u;

      final repo = BookingRepository.instance;
      List<BookingModel> upcoming;
      List<BookingModel> past;

      try {
        upcoming = await repo.listUpcoming(uid: _me!.uid, isTherapist: _isTherapist);
      } catch (_) {
        upcoming = await repo.listUpcoming(uid: _me!.uid, isTherapist: _isTherapist);
      }

      try {
        past = await repo.listPast(uid: _me!.uid, isTherapist: _isTherapist);
      } catch (_) {
        past = await repo.listPast(uid: _me!.uid, isTherapist: _isTherapist);
      }

      if (!mounted) return;
      setState(() {
        _upcoming = upcoming;
        _past = past;
      });
    } catch (e) {
      _error = 'Failed to load bookings: $e';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _reschedule(BookingModel row) async {
    final updated = await Navigator.pushNamed(
      context,
      '/reschedule-booking',
      arguments: {
        'bookingId': row.id,
        'therapistId': row.therapistId,
        'therapistDocId': row.therapistDocId,
        'therapistName': row.therapistName,
        'price': row.price,
        'currency': row.currency,
        'startAt': row.startAt.toIso8601String(),
        'date': row.slotDate,
        'time': row.slotTime,
      },
    );
    if (!mounted) return;
    if (updated is Map<String, dynamic>) {
      final id = (updated['bookingId'] ?? updated['id'])?.toString();
      final idx = _upcoming.indexWhere((e) => e.id == id);
      if (idx != -1) {
        final start = DateTime.tryParse(updated['startAt'] as String? ?? '') ?? row.startAt;
        setState(() {
          _upcoming[idx] = BookingModel.fromFirestore(
            _upcoming[idx].id,
            {
              ..._upcoming[idx].toRoutePayload(),
              'startAt': start.toIso8601String(),
              'date': updated['date'] ?? row.slotDate,
              'time': updated['time'] ?? row.slotTime,
              'status': 'rescheduled',
            },
          );
        });
      }
      // Re-pull from repo to reflect server state and new filters
      await _bootstrap();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Booking updated.')));
    }
  }

  Future<void> _cancel(BookingModel row) async {
    final ctrl = TextEditingController();
    final reason = await showDialog<String?>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Cancel this booking?'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: 'Reason (optional)',
            hintText: 'e.g., schedule conflict',
          ),
          minLines: 1,
          maxLines: 3,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, null), child: const Text('Keep booking')),
          FilledButton(onPressed: () => Navigator.pop(context, ctrl.text.trim()), child: const Text('Cancel booking')),
        ],
      ),
    );
    if (reason == null) return;

    try {
      await BookingRepository.instance.cancel(bookingId: row.id, reason: reason);
      if (!mounted) return;

      // Local optimistic update
      setState(() {
        _upcoming.removeWhere((e) => e.id == row.id);
        _past = [
          BookingModel.fromFirestore(row.id, {...row.toRoutePayload(), 'status': 'cancelled'}),
          ..._past
        ];
      });

      // Re-pull from repo so the lists fully match server + filters after reload
      await _bootstrap();

      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Booking canceled.')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not cancel: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('My bookings')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('My bookings')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _bootstrap, child: const Text('Retry')),
            ]),
          ),
        ),
      );
    }

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('My bookings'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () {
              Navigator.pushNamedAndRemoveUntil(context, '/home', (_) => false);
            },
          ),
        ),
        body: RefreshIndicator(
          onRefresh: _bootstrap,
          child: TabBarView(
            children: [
              _BookingsList(
                roleIsTherapist: _isTherapist,
                items: _upcoming,
                onReschedule: _reschedule,
                onCancel: _cancel,
              ),
              _BookingsList(
                roleIsTherapist: _isTherapist,
                items: _past,
                showActions: false,
                onReschedule: (_) {},
                onCancel: (_) {},
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BookingsList extends StatelessWidget {
  final List<BookingModel> items;
  final bool showActions;
  final bool roleIsTherapist;
  final void Function(BookingModel) onReschedule;
  final void Function(BookingModel) onCancel;

  const _BookingsList({
    required this.items,
    required this.onReschedule,
    required this.onCancel,
    required this.roleIsTherapist,
    this.showActions = true,
  });

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return ListView(
        children: const [
          SizedBox(height: 80),
          Center(child: Text('No bookings.')),
        ],
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (_, i) {
        final it = items[i];
        final peerName = roleIsTherapist ? it.userName : it.therapistName;
        final avatar = _initials(peerName);
        return Column(
          children: [
            Card(
              elevation: 0,
              shape: _borderedShape(context),
              child: ListTile(
                leading: CircleAvatar(child: Text(avatar)),
                title: Text(peerName),
                subtitle: Text('${it.slotDate} • ${it.slotTime}'),
                trailing: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('${_currencyPrefix(it.currency)}${it.price}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(_prettyStatus(it.status), style: Theme.of(context).textTheme.labelSmall),
                  ],
                ),
                onTap: () {
                  if (roleIsTherapist) {
                    Navigator.pushNamed(context, '/chats', arguments: {'peerName': it.userName});
                  } else {
                    Navigator.pushNamed(context, '/therapist-detail', arguments: {
                      'therapistUid': it.therapistId,
                      'docId': it.therapistDocId,
                      'name': it.therapistName,
                      'price': it.price,
                      'currency': it.currency,
                      'avatar': avatar,
                    });
                  }
                },
              ),
            ),
            if (showActions)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                child: Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => onReschedule(it),
                      icon: const Icon(Icons.schedule_rounded),
                      label: const Text('Reschedule'),
                    ),
                    const SizedBox(width: 8),
                    TextButton.icon(
                      onPressed: () => onCancel(it),
                      icon: const Icon(Icons.close_rounded),
                      label: const Text('Cancel'),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  String _prettyStatus(BookingStatus s) {
    switch (s) {
      case BookingStatus.completed:
        return 'Completed';
      case BookingStatus.cancelled:
        return 'Canceled';
      case BookingStatus.rescheduled:
        return 'Rescheduled';
      case BookingStatus.scheduled:
        return 'Upcoming';
      case BookingStatus.upcoming:
        return 'Upcoming';
    }
  }
}

// ---- helpers ---------------------------------------------------------------

RoundedRectangleBorder _borderedShape(BuildContext context) => RoundedRectangleBorder(
  borderRadius: BorderRadius.circular(12),
  side: BorderSide(color: Theme.of(context).dividerColor.withOpacity(0.5)),
);

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
  if (parts.isEmpty) return 'U';
  if (parts.length == 1) return parts.first[0].toUpperCase();
  return (parts.first[0] + parts.last[0]).toUpperCase();
}

String _currencyPrefix(String cur) {
  switch (cur.toUpperCase()) {
    case 'USD':
      return '\$';
    case 'PKR':
      return '₨ ';
    case 'EUR':
      return '€';
    case 'GBP':
      return '£';
    default:
      return '';
  }
}
