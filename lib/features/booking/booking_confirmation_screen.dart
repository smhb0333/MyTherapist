// lib/features/booking/booking_confirmation_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/booking_model.dart';
import '../../repositories/booking_repository.dart';

class BookingConfirmationScreen extends StatefulWidget {
  const BookingConfirmationScreen({super.key});

  @override
  State<BookingConfirmationScreen> createState() => _BookingConfirmationScreenState();
}

class _BookingConfirmationScreenState extends State<BookingConfirmationScreen> {
  bool _loading = true;
  String? _error;
  bool _didBootstrap = false;

  BookingModel? _booking;
  String? _avatarText;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_didBootstrap) {
      _didBootstrap = true;
      _load();
    }
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final args = (ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?) ?? {};
      BookingModel? data;

      final id = (args['id'] ?? args['bookingId'])?.toString();
      if (id != null && id.isNotEmpty) {
        data = await BookingRepository.instance.getById(id);
      }
      data ??= BookingModel.fromFirestore(args['id']?.toString() ?? 'temp', args);

      _booking = data;
      _avatarText = _initials(_booking?.therapistName ?? 'Therapist');

      if (mounted) setState(() {});
    } catch (e) {
      _error = 'Failed to load confirmation: $e';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _copyDetails() async {
    final b = _booking!;
    final when = '${b.slotDate} • ${b.slotTime}';
    final text =
        'Booking ${b.id}\n'
        'Therapist: ${b.therapistName}\n'
        'When: $when\n'
        'Length: ${b.sessionMinutes} min\n'
        'Amount: ${_currencyPrefix(b.currency)}${b.price} (${b.paymentMethod})\n'
        '${b.notes.trim().isNotEmpty ? 'Notes: ${b.notes}\n' : ''}'
        'Status: ${b.status.name.toUpperCase()}';
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Details copied')));
  }

  Future<void> _showIcs() async {
    final b = _booking!;
    final ics = _buildIcs(
      uid: b.id,
      title: 'Therapy Session — ${b.therapistName}',
      start: b.startAt,
      end: b.startAt.add(Duration(minutes: b.sessionMinutes)),
      description: b.notes.isNotEmpty ? b.notes : 'Therapy session',
    );
    if (!mounted) return;
    await showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Add to calendar (.ics)', style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              border: Border.all(color: Theme.of(context).dividerColor.withOpacity(0.5)),
              borderRadius: BorderRadius.circular(8),
            ),
            padding: const EdgeInsets.all(12),
            child: SelectableText(ics, style: const TextStyle(fontFamily: 'monospace')),
          ),
          const SizedBox(height: 12),
          Row(children: [
            OutlinedButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: ics));
                if (context.mounted) {
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ICS copied')));
                }
              },
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: const Text('Copy ICS'),
            ),
            const SizedBox(width: 8),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
          ])
        ]),
      ),
    );
  }

  void _goBookings() => Navigator.pushNamed(context, '/booking-history');
  void _goHome()     => Navigator.pushNamedAndRemoveUntil(context, '/home', (_) => false);
  void _messageTherapist() {
    final b = _booking!;
    Navigator.pushNamed(context, '/chats', arguments: {
      'peerId': b.therapistId ?? b.therapistDocId,
      'peerName': b.therapistName,
    });
  }
  void _bookAnother() {
    final b = _booking!;
    Navigator.pushNamedAndRemoveUntil(context, '/booking', (_) => false, arguments: {
      'therapistId': b.therapistId ?? b.therapistDocId,
      'therapistName': b.therapistName,
      'price': b.price,
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context); final scheme = theme.colorScheme;

    if (_loading) {
      return Scaffold(appBar: AppBar(title: const Text('Booking confirmed')), body: const Center(child: CircularProgressIndicator()));
    }
    if (_error != null || _booking == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Booking confirmed')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(_error ?? 'Could not load booking', textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _load, child: const Text('Retry')),
            ]),
          ),
        ),
      );
    }

    final b = _booking!;
    final when = '${b.slotDate} • ${b.slotTime}';

    return Scaffold(
      appBar: AppBar(title: const Text('Booking confirmed'),automaticallyImplyLeading: false,),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
            children: [
              Icon(Icons.check_circle_rounded, size: 72, color: scheme.primary),
              const SizedBox(height: 12),
              Text('You’re all set!', textAlign: TextAlign.center, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              const Text('Your session has been booked successfully.', textAlign: TextAlign.center),
              const SizedBox(height: 16),

              Card(
                elevation: 0, shape: _borderedShape(context),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(children: [
                    CircleAvatar(radius: 26, child: Text(_avatarText ?? _initials(b.therapistName))),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(b.therapistName, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Row(children: [const Icon(Icons.event_rounded, size: 18), const SizedBox(width: 4), Expanded(child: Text(when))]),
                    ])),
                    Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text('${_currencyPrefix(b.currency)}${b.price}', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text(b.paymentMethod, style: theme.textTheme.labelSmall),
                      const SizedBox(height: 6),
                      _StatusChip(status: b.status.name),
                    ]),
                  ]),
                ),
              ),

              const SizedBox(height: 12),

              Card(
                elevation: 0, shape: _borderedShape(context),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    _InfoRow(icon: Icons.timer_rounded, label: 'Session length', value: '${b.sessionMinutes} min'),
                    const SizedBox(height: 8),
                    _InfoRow(icon: Icons.receipt_long_rounded, label: 'Reference', value: b.id),
                    const SizedBox(height: 8),
                    _InfoRow(icon: Icons.workspace_premium_rounded, label: 'Status', value: b.status.name.toUpperCase()),
                    if (b.notes.trim().isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text('Notes', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      Container(
                        decoration: BoxDecoration(color: scheme.surfaceVariant.withOpacity(0.4), borderRadius: BorderRadius.circular(8)),
                        padding: const EdgeInsets.all(12),
                        child: Text(b.notes),
                      ),
                    ],
                  ]),
                ),
              ),

              const SizedBox(height: 16),

              Wrap(
                spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
                OutlinedButton.icon(onPressed: _copyDetails, icon: const Icon(Icons.copy_rounded, size: 18), label: const Text('Copy details')),
                OutlinedButton.icon(onPressed: _showIcs, icon: const Icon(Icons.event_available_rounded, size: 18), label: const Text('Add to calendar (.ics)')),
                OutlinedButton.icon(onPressed: _messageTherapist, icon: const Icon(Icons.chat_bubble_rounded, size: 18), label: const Text('Message therapist')),
                OutlinedButton.icon(onPressed: _bookAnother, icon: const Icon(Icons.add_rounded, size: 18), label: const Text('Book another')),
              ],
              ),

              const SizedBox(height: 20),
              FilledButton.icon(onPressed: _goBookings, icon: const Icon(Icons.history_rounded), label: const Text('View my bookings')),
              const SizedBox(height: 8),
              TextButton(onPressed: _goHome, child: const Text('Go to Home')),
            ],
          ),
        ),
      ),
    );
  }

  // helpers
  String _buildIcs({required String uid, required String title, required DateTime start, required DateTime end, String? description}) {
    String fmt(DateTime d) {
      final u = d.toUtc(); String two(int v) => v.toString().padLeft(2, '0');
      return '${u.year}${two(u.month)}${two(u.day)}T${two(u.hour)}${two(u.minute)}${two(u.second)}Z';
    }
    final now = DateTime.now();
    final dtstamp = fmt(now); final dtstart = fmt(start); final dtend = fmt(end);
    String esc(String s) => s.replaceAll('\\', '\\\\').replaceAll('\n', '\\n').replaceAll(',', '\\,').replaceAll(';', '\\;');
    return [
      'BEGIN:VCALENDAR','VERSION:2.0','PRODID:-//MyTherapist//Booking//EN','BEGIN:VEVENT',
      'UID:$uid@mytherapist','DTSTAMP:$dtstamp','DTSTART:$dtstart','DTEND:$dtend','SUMMARY:${esc(title)}',
      if (description != null && description.trim().isNotEmpty) 'DESCRIPTION:${esc(description)}',
      'END:VEVENT','END:VCALENDAR',
    ].join('\n');
  }

  String _currencyPrefix(String cur) { switch (cur.toUpperCase()) { case 'USD': return '\$'; case 'PKR': return '₨ '; case 'EUR': return '€'; case 'GBP': return '£'; default: return ''; } }
  String _initials(String name) { final p = name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList(); if (p.isEmpty) return 'U'; if (p.length==1) return p.first[0].toUpperCase(); return (p.first[0]+p.last[0]).toUpperCase(); }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.label, required this.value});
  final IconData icon; final String label; final String value;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(children: [
      Icon(icon, size: 18, color: scheme.primary), const SizedBox(width: 8),
      Text('$label: ', style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
      Flexible(child: Text(value)),
    ]);
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status}); final String status;
  @override
  Widget build(BuildContext context) {
    final s = status.toLowerCase(); Color bg; Color fg;
    switch (s) { case 'scheduled': bg=Colors.green.withOpacity(0.12); fg=Colors.green.shade800; break;
      case 'completed': bg=Colors.blue.withOpacity(0.12); fg=Colors.blue.shade800; break;
      case 'cancelled': bg=Colors.red.withOpacity(0.12); fg=Colors.red.shade800; break;
      case 'rescheduled': bg=Colors.orange.withOpacity(0.12); fg=Colors.orange.shade800; break;
      default: bg=Theme.of(context).colorScheme.surfaceVariant; fg=Theme.of(context).colorScheme.onSurfaceVariant; }
    return Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
        child: Text(s[0].toUpperCase()+s.substring(1), style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w700)));
  }
}

RoundedRectangleBorder _borderedShape(BuildContext context) => RoundedRectangleBorder(
  borderRadius: BorderRadius.circular(12),
  side: BorderSide(color: Theme.of(context).dividerColor.withOpacity(0.5)),
);
