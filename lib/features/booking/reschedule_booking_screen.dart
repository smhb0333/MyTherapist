// lib/features/booking/reschedule_booking_screen.dart
import 'package:flutter/material.dart';

import '../../repositories/booking_repository.dart';

class RescheduleBookingScreen extends StatefulWidget {
  const RescheduleBookingScreen({super.key});

  @override
  State<RescheduleBookingScreen> createState() => _RescheduleBookingScreenState();
}

class _RescheduleBookingScreenState extends State<RescheduleBookingScreen> {
  bool _loading = true;
  bool _saving = false;
  String? _error;
  bool _didBootstrap = false;
  bool _dirty = false;

  String? _bookingId;
  String _therapistName = 'Therapist';
  String? _therapistId;
  String? _therapistDocId;
  String? _avatarText;
  int _price = 50;
  String _currency = 'USD';

  DateTime? _currentStartAt;
  String? _currentDate;
  String? _currentTime;

  late DateTime _date;
  String? _time;
  final TextEditingController _reasonCtrl = TextEditingController();

  List<DateTime> _availableSlots = const [];

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didBootstrap) return;
    _didBootstrap = true;
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final args = (ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?) ?? {};
      _bookingId = (args['bookingId'] ?? args['id'])?.toString();
      _therapistId = (args['therapistId'] ?? args['therapistUid'])?.toString();
      _therapistDocId = (args['therapistDocId'] ?? args['docId'] ?? args['email'])?.toString();
      _therapistName = (args['therapistName'] as String?)?.trim().isNotEmpty == true ? args['therapistName'] as String : _therapistName;
      _price = (args['price'] as num?)?.toInt() ?? _price;
      _currency = ((args['currency'] as String?) ?? _currency).toUpperCase();

      final startAt = (args['startAt'] as String?);
      if (startAt != null) _currentStartAt = DateTime.tryParse(startAt);
      _currentDate = (args['date'] as String?) ?? _currentDate;
      _currentTime = (args['time'] as String?) ?? _currentTime;

      _avatarText = _initials(_therapistName);
      final initial = _currentStartAt ?? _composeFromSlot(_currentDate, _currentTime) ?? DateTime.now().add(const Duration(days: 1));
      _date = DateTime(initial.year, initial.month, initial.day);
      _time ??= _prettyTime(initial);

      // availability
      final t = await BookingRepository.instance.getTherapistByIdOrUid(_therapistDocId ?? _therapistId ?? '');
      if (t != null) {
        _availableSlots = await BookingRepository.instance.therapistAvailabilityFromDoc(t);
      }

      final todaySlots = _slotsForDate(_date);
      if (!todaySlots.contains(_time)) _time = null;

      if (mounted) setState(() {});
    } catch (e) {
      _error = 'Failed to load: $e';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<String> _slotsForDate(DateTime day) {
    final matches = _availableSlots.where((dt) => dt.year == day.year && dt.month == day.month && dt.day == day.day);
    if (matches.isNotEmpty) {
      final list = matches.map(_prettyTime).whereType<String>().toSet().toList();
      list.sort(_cmpTime);
      return list;
    }
    final weekday = day.weekday;
    final base = ['10:00 AM', '11:30 AM', '1:00 PM', '3:00 PM', '5:30 PM', '7:00 PM'];
    return weekday == DateTime.sunday ? base.where((t) => t.compareTo('1:00 PM') >= 0).toList() : base;
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date.isBefore(now) ? now : _date,
      firstDate: now,
      lastDate: now.add(const Duration(days: 60)),
    );
    if (picked != null) {
      setState(() {
        _date = DateTime(picked.year, picked.month, picked.day);
        final todaySlots = _slotsForDate(_date);
        if (!todaySlots.contains(_time)) _time = null;
        _dirty = true;
      });
    }
  }

  Future<void> _save() async {
    if (_time == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please choose a time slot')));
      return;
    }
    setState(() => _saving = true);
    try {
      final newStart = _composeFromSlot(_fmtYmd(_date), _time!)!;
      final updated = await BookingRepository.instance.reschedule(
        bookingId: _bookingId!,
        newStartAt: newStart,
        reason: _reasonCtrl.text.trim().isEmpty ? null : _reasonCtrl.text.trim(),
      );

      if (!mounted) return;
      Navigator.pop(context, {
        'bookingId': updated.id,
        'date': updated.slotDate,
        'time': updated.slotTime,
        'startAt': updated.startAt.toIso8601String(),
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not reschedule: $e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<bool> _confirmDiscardIfDirty() async {
    if (!_dirty || _saving) return true;
    final res = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text('You have unsaved changes. Leave without saving?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Stay')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Discard')),
        ],
      ),
    );
    return res ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context); final scheme = theme.colorScheme;
    if (_loading) {
      return Scaffold(appBar: AppBar(title: const Text('Reschedule booking')), body: const Center(child: CircularProgressIndicator()));
    }
    if (_error != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Reschedule booking')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _load, child: const Text('Retry')),
            ]),
          ),
        ),
      );
    }

    final todaySlots = _slotsForDate(_date);

    return WillPopScope(
      onWillPop: _confirmDiscardIfDirty,
      child: Scaffold(
        appBar: AppBar(title: const Text('Reschedule booking')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          children: [
            Card(
              elevation: 0, shape: _borderedShape(context),
              child: Padding(
                padding: const EdgeInsets.all(12.0),
                child: Row(children: [
                  CircleAvatar(radius: 26, child: Text(_avatarText ?? _initials(_therapistName))),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_therapistName, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text('Current: ${_currentDate ?? '—'} • ${_currentTime ?? '—'}', style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                  ])),
                  Text('${_currencyPrefix(_currency)}$_price', style: const TextStyle(fontWeight: FontWeight.w800)),
                ]),
              ),
            ),
            const SizedBox(height: 12),

            Text('New date', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _pickDate,
              child: InputDecorator(decoration: const InputDecoration(labelText: 'Date'), child: Text(_fmtYmd(_date))),
            ),

            const SizedBox(height: 16),

            Row(children: [
              Text('New time', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(width: 8),
              if (_availableSlots.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: scheme.surfaceVariant.withOpacity(0.6), borderRadius: BorderRadius.circular(999)),
                  child: Text('${todaySlots.length}', style: theme.textTheme.labelSmall),
                ),
            ]),
            const SizedBox(height: 8),
            if (todaySlots.isEmpty)
              _EmptyCard(text: 'No therapist availability on this date. Please pick another day.')
            else
              Wrap(
                spacing: 8, runSpacing: -6,
                children: [
                  for (final s in todaySlots)
                    ChoiceChip(label: Text(s), selected: _time == s, onSelected: (_) => setState(() { _time = s; _dirty = true; })),
                ],
              ),

            const SizedBox(height: 16),

            TextFormField(
              controller: _reasonCtrl,
              minLines: 2, maxLines: 4,
              decoration: const InputDecoration(labelText: 'Reason for rescheduling (optional)', helperText: 'This note may be visible to your therapist.'),
              onChanged: (_) => _dirty = true,
            ),

            const SizedBox(height: 20),

            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save_rounded),
              label: const Text('Save changes'),
            ),
          ],
        ),
      ),
    );
  }

  // helpers
  String _fmtYmd(DateTime d) { final m = d.month.toString().padLeft(2, '0'); final day = d.day.toString().padLeft(2, '0'); return '${d.year}-$m-$day'; }
  String? _prettyTime(DateTime? dt) { if (dt == null) return null; final h = dt.hour; final m = dt.minute.toString().padLeft(2, '0'); final ap = h < 12 ? 'AM' : 'PM'; final hh = (h % 12 == 0) ? 12 : (h % 12); return '$hh:$m $ap'; }
  String _currencyPrefix(String cur) { switch (cur.toUpperCase()) { case 'USD': return '\$'; case 'PKR': return '₨ '; case 'EUR': return '€'; case 'GBP': return '£'; default: return ''; } }
  String _initials(String name) { final parts = name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList(); if (parts.isEmpty) return 'U'; if (parts.length == 1) return parts.first[0].toUpperCase(); return (parts.first[0] + parts.last[0]).toUpperCase(); }
  DateTime? _composeFromSlot(String? date, String? time) { if (date == null || time == null) return null; try { final p=time.split(' '); final hm=p.first.split(':'); final am=p.length<2?true:p[1].toUpperCase()=='AM'; int h=int.tryParse(hm[0])??0; final m=int.tryParse(hm[1])??0; h=(h%12)+(am?0:12); final d=DateTime.parse(date); return DateTime(d.year,d.month,d.day,h,m); } catch(_){ return null; } }
  int _cmpTime(String a, String b) { final da=_composeFromSlot(_fmtYmd(_date), a)!; final db=_composeFromSlot(_fmtYmd(_date), b)!; return da.compareTo(db); }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({required this.text}); final String text;
  @override
  Widget build(BuildContext context) {
    final border = BorderSide(color: Theme.of(context).dividerColor.withOpacity(0.5));
    return Card(elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: border),
      child: Padding(padding: const EdgeInsets.all(16), child: Text(text)),
    );
  }
}

RoundedRectangleBorder _borderedShape(BuildContext context) => RoundedRectangleBorder(
  borderRadius: BorderRadius.circular(12),
  side: BorderSide(color: Theme.of(context).dividerColor.withOpacity(0.5)),
);
