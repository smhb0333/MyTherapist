// lib/features/booking/booking_screen.dart
import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../repositories/booking_repository.dart';
import '../../models/schedule_model.dart'; // kDaysOfWeek, DayCfg, ScheduleV2

class BookingScreen extends StatefulWidget {
  const BookingScreen({super.key});

  @override
  State<BookingScreen> createState() => _BookingScreenState();
}

class _BookingScreenState extends State<BookingScreen> {
  bool _loading = true;
  String? _error;
  bool _didBootstrap = false;

  // therapist
  String? _therapistDocId; // therapists/{docId}
  String? _therapistUid;   // therapists.uid (might match docId)
  String _therapistName = 'Therapist';
  String? _therapistAvatarText;

  // pricing + duration
  int _price = 50;
  String _currency = 'USD';
  int _baseSessionMinutes = 50;       // therapist default
  int _selectedMinutes   = 50;        // UI-selected (25 or 50)

  // selection
  DateTime _date = _justDate(DateTime.now().add(const Duration(days: 1)));
  String? _time;
  final _notesCtrl = TextEditingController();

  // schedule
  ScheduleV2? _schedule;
  final int _leadMinutes = 30;  // hide slots within next X minutes
  final int _windowDays = 60;   // browse next X days

  // booked ranges cache => "YYYY-MM-DD" -> list of DateTimeRange
  final Map<String, List<DateTimeRange>> _bookedByDay = {};

  // calendar strip cache
  late final List<DateTime> _days = List<DateTime>.generate(
    _windowDays + 1,
        (i) => _justDate(DateTime.now().add(Duration(days: i))),
  );

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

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
      final argId = (args['therapistId'] as String?)?.trim();
      _therapistName = (args['therapistName'] as String?)?.trim() ?? _therapistName;
      _price = (args['price'] as num?)?.toInt() ?? _price;

      // optional preselect
      final pre = args['slot'];
      if (pre is Map) {
        final day = (pre['day'] as String?)?.toLowerCase().trim();
        final time = (pre['time'] as String?)?.trim();
        if (day == 'today') _date = _justDate(DateTime.now());
        if (day == 'tomorrow') _date = _justDate(DateTime.now().add(const Duration(days: 1)));
        if (time != null && time.isNotEmpty) _time = time;
      }

      // Resolve therapist & schedule
      if (argId != null && argId.isNotEmpty) {
        final t = await BookingRepository.instance.getTherapistByIdOrUid(argId);
        if (t != null) {
          _therapistDocId = t['__docId'] as String?;
          _therapistUid = (t['uid'] as String?)?.trim() ?? argId;
          _therapistName = (t['name'] as String?)?.trim().isNotEmpty == true ? t['name'] as String : _therapistName;
          _price = (t['pricePerSession'] as num?)?.toInt() ?? _price;
          _currency = ((t['currency'] as String?) ?? _currency).toUpperCase();

          _baseSessionMinutes = (t['sessionMinutes'] as num?)?.toInt() ?? _baseSessionMinutes;
          _selectedMinutes    = _baseSessionMinutes; // start at therapist default

          final avatar = (t['avatar'] as String?)?.trim();
          _therapistAvatarText = (avatar != null && avatar.isNotEmpty) ? avatar : _initials(_therapistName);

          _schedule = await _fetchScheduleV2(_therapistDocId ?? _therapistUid ?? argId) ?? ScheduleV2.initial();
        } else {
          _therapistUid = argId;
          _therapistAvatarText = _initials(_therapistName);
          _schedule = ScheduleV2.initial();
        }
      } else {
        _therapistAvatarText = _initials(_therapistName);
        _schedule = ScheduleV2.initial();
      }

      // Load existing bookings (no composite index needed)
      await _loadBookedRangesNoIndex();

      // Ensure date with free slots & pre-pick first slot
      await _ensureDateHasSlots();

      if (mounted) setState(() {});
    } catch (e) {
      _error = 'Failed to load: $e';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<ScheduleV2?> _fetchScheduleV2(String idOrUid) async {
    try {
      final doc = await FirebaseFirestore.instance.collection('therapists').doc(idOrUid).get();
      final data = doc.data();
      if (data != null && data['scheduleV2'] is Map<String, dynamic>) {
        return ScheduleV2.fromFirestore((data['scheduleV2'] as Map).cast<String, dynamic>());
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadBookedRangesNoIndex() async {
    _bookedByDay.clear();

    final idsToQuery = <String, String>{};
    if (_therapistUid != null && _therapistUid!.isNotEmpty) {
      idsToQuery['therapistUid'] = _therapistUid!;
    }
    if (_therapistDocId != null && _therapistDocId!.isNotEmpty) {
      idsToQuery['therapistDocId'] = _therapistDocId!;
    }
    if (idsToQuery.isEmpty) return;

    final from = _justDate(DateTime.now());
    final toExclusive = _justDate(DateTime.now().add(Duration(days: _windowDays + 1)));

    final seen = <String>{};
    for (final entry in idsToQuery.entries) {
      final snap = await FirebaseFirestore.instance
          .collection('bookings')
          .where(entry.key, isEqualTo: entry.value)
          .get(); // equality only => no composite index

      for (final doc in snap.docs) {
        if (!seen.add(doc.id)) continue; // dedupe between the two fields
        final m = doc.data();
        final st = m['startAt'];
        DateTime? start;
        if (st is Timestamp) start = st.toDate(); else if (st is String) start = DateTime.tryParse(st);
        if (start == null) continue;

        if (start.isBefore(from) || !start.isBefore(toExclusive)) continue; // window filter

        final mins = (m['sessionMinutes'] is num) ? (m['sessionMinutes'] as num).toInt() : _baseSessionMinutes;
        final end = start.add(Duration(minutes: mins));

        final status = (m['status']?.toString().toLowerCase() ?? 'confirmed');
        final cancelled = (m['cancelled'] == true) ||
            status == 'cancelled' || status == 'canceled' || status == 'declined' || status == 'refunded';
        if (cancelled) continue;

        final key = _ymd(_justDate(start));
        (_bookedByDay[key] ??= <DateTimeRange>[]).add(DateTimeRange(start: start, end: end));
      }
    }
  }

  Future<void> _ensureDateHasSlots() async {
    final sched = _schedule;
    if (sched == null) return;

    final todaySlots = _generateSlotsForDate(sched, _date, _selectedMinutes, _leadMinutes);
    if (todaySlots.isNotEmpty) {
      final asStrings = todaySlots.map(_fmtTime).toList();
      if (_time != null && !asStrings.contains(_time)) _time = null;
      _time ??= asStrings.firstOrNull;
      return;
    }

    final now = _justDate(DateTime.now());
    for (int i = 0; i <= _windowDays; i++) {
      final d = _justDate(now.add(Duration(days: i)));
      final slots = _generateSlotsForDate(sched, d, _selectedMinutes, _leadMinutes);
      if (slots.isNotEmpty) {
        _date = d;
        _time = _fmtTime(slots.first);
        return;
      }
    }
  }

  List<String> get _slotsForDay {
    final sched = _schedule;
    if (sched == null) return const [];
    final starts = _generateSlotsForDate(sched, _date, _selectedMinutes, _leadMinutes);
    if (starts.isEmpty) return const [];
    final vals = starts.map(_fmtTime).toList()..sort((a, b) => _cmpTime(a, b));
    return vals;
  }

  List<DateTime> _generateSlotsForDate(
      ScheduleV2 schedule,
      DateTime date,
      int sessionMinutes,
      int leadMinutes,
      ) {
    if (!schedule.accepting) return const [];

    final dow = ['Mon','Tue','Wed','Thu','Fri','Sat','Sun'][date.weekday - 1];
    final cfg = schedule.daySettings[dow] ?? DayCfg.closed();
    if (!cfg.open) return const [];
    if (cfg.end <= cfg.start || cfg.interval < 5) return const [];

    final day0 = _justDate(date);
    final workStart   = day0.add(Duration(minutes: cfg.start));
    final workEnd     = day0.add(Duration(minutes: cfg.end));
    final latestStart = workEnd.subtract(Duration(minutes: sessionMinutes));
    if (!latestStart.isAfter(workStart)) return const [];

    final nowLead = DateTime.now().add(Duration(minutes: leadMinutes));
    final out = <DateTime>[];
    final booked = _bookedByDay[_ymd(day0)] ?? const <DateTimeRange>[];

    bool overlaps(List<DateTimeRange> ranges, DateTime s, DateTime e) {
      for (final r in ranges) {
        if (s.isBefore(r.end) && r.start.isBefore(e)) return true;
      }
      return false;
    }

    for (DateTime t = workStart; !t.isAfter(latestStart); t = t.add(Duration(minutes: cfg.interval))) {
      final slotEnd = t.add(Duration(minutes: sessionMinutes));
      if (t.isBefore(nowLead)) continue;                         // too soon / past
      if (overlaps(schedule.timeOff, t, slotEnd)) continue;      // therapist time-off
      if (overlaps(booked, t, slotEnd)) continue;                // already reserved
      out.add(t);
    }
    return out;
  }

  Future<void> _continueToCheckout() async {
    if (_time == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please choose a time slot')),
      );
      return;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Sign in required'),
          content: const Text('Please sign in to continue to checkout.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Sign in')),
          ],
        ),
      );
      if (go == true && mounted) Navigator.pushNamed(context, '/login');
      return;
    }

    final startAt = _mergeDateAndTime(_date, _time!);

    if (!mounted) return;
    Navigator.pushNamed(
      context,
      '/checkout',
      arguments: {
        'therapistId': _therapistUid ?? _therapistDocId,
        'therapistDocId': _therapistDocId,
        'therapistName': _therapistName,
        'sessionMinutes': _selectedMinutes, // <- use selection
        'price': _price,
        'currency': _currency,
        'startAt': startAt.toIso8601String(),
        'notes': _notesCtrl.text.trim(),
      },
    );
  }

  // ------------------------------- UI ---------------------------------------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Book a session')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Book a session')),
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

    final daySlots = _slotsForDay;
    final monthTitle = _monthLabel(_date);

    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: Text('${_selectedMinutes} min lesson'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(24),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('To discuss your level and learning plan',
                style: theme.textTheme.labelMedium),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          // Therapist summary
          Card(
            elevation: 0,
            shape: _borderedShape(context),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  CircleAvatar(radius: 26, child: Text(_therapistAvatarText ?? _initials(_therapistName))),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(_therapistName, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Row(children: [
                        const Icon(Icons.timer_rounded, size: 18),
                        const SizedBox(width: 4),
                        Text('$_selectedMinutes min'), // <- selected
                        const SizedBox(width: 12),
                        const Icon(Icons.attach_money_rounded, size: 18),
                        const SizedBox(width: 2),
                        Text('${_currencyPrefix(_currency)}$_price'),
                      ]),
                    ]),
                  ),
                  IconButton(
                    tooltip: 'View profile',
                    onPressed: () => Navigator.pushNamed(
                      context,
                      '/therapist-detail',
                      arguments: {
                        'therapistId': _therapistUid ?? _therapistDocId,
                        'therapistUid': _therapistUid,
                        'name': _therapistName,
                        'price': _price,
                        'avatar': _therapistAvatarText ?? _initials(_therapistName),
                      },
                    ),
                    icon: const Icon(Icons.open_in_new_rounded),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Duration segmented control (25 / 50)
          _DurationSegment(
            selected: _selectedMinutes,
            // if you want to hide 25-min, set showTwentyFive: false
            showTwentyFive: true,
            onChanged: (m) async {
              if (_selectedMinutes == m) return;
              setState(() {
                _selectedMinutes = m;
                _time = null; // reset selected time
              });
              await _ensureDateHasSlots();
            },
            altMinutes: _baseSessionMinutes,
          ),
          const SizedBox(height: 12),

          // Month header + Today jump
          Row(
            children: [
              Text(monthTitle, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              const Spacer(),
              TextButton(
                onPressed: () {
                  setState(() {
                    _date = _justDate(DateTime.now());
                    _time = null;
                  });
                },
                child: const Text('Today'),
              ),
            ],
          ),

          // Horizontal calendar strip (next 60 days)
          SizedBox(
            height: 80,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _days.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final d = _days[i];
                final bool isSelected = _isSameDay(d, _date);
                final bool hasSlots = _generateSlotsForDate(_schedule!, d, _selectedMinutes, _leadMinutes).isNotEmpty;
                return _DayPill(
                  date: d,
                  selected: isSelected,
                  enabled: hasSlots,
                  onTap: hasSlots
                      ? () => setState(() {
                    _date = d;
                    final daySlots = _slotsForDay;
                    if (!daySlots.contains(_time)) _time = null;
                    if (_time == null && daySlots.isNotEmpty) _time = daySlots.first;
                  })
                      : null,
                );
              },
            ),
          ),

          const SizedBox(height: 6),
          Text('In your time zone, ${_tzOffset()}',
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.textTheme.bodyMedium?.color?.withOpacity(.70))),
          const SizedBox(height: 12),

          // ---- Grouped slots like screenshots ----
          if ((_schedule?.accepting ?? true) == false)
            const _HintCard(text: 'Therapist is not accepting new bookings right now.', icon: Icons.pause_circle_outline_rounded)
          else if (daySlots.isEmpty)
            const _HintCard(text: 'No time slots available. Swipe the dates to pick another day.', icon: Icons.info_outline_rounded)
          else
            _SlotGroups(
              slots: daySlots,
              selected: _time,
              onPick: (s) => setState(() => _time = s),
            ),

          const SizedBox(height: 16),

          // Notes
          TextFormField(
            controller: _notesCtrl,
            minLines: 3,
            maxLines: 5,
            decoration: const InputDecoration(
              labelText: 'Notes for your therapist (optional)',
              helperText: 'Share context or goals for this session.',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 20),

          // Policy + price
          Card(
            elevation: 0,
            shape: _borderedShape(context),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(Icons.verified_user_rounded, size: 18, color: scheme.primary),
                  const SizedBox(width: 8),
                  Text('Simple policy', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                ]),
                const SizedBox(height: 6),
                Text(
                  'You can reschedule up to 12 hours before the session. '
                      'Your contact details are shared securely with the therapist after booking.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                Row(children: [
                  const Icon(Icons.attach_money_rounded, size: 18),
                  const SizedBox(width: 4),
                  Text('Total: ${_currencyPrefix(_currency)}$_price  •  $_selectedMinutes min'),
                ]),
              ]),
            ),
          ),
          const SizedBox(height: 16),

          FilledButton.icon(
            onPressed: _continueToCheckout,
            icon: const Icon(Icons.arrow_forward_rounded),
            label: const Text('Continue to checkout'),
          ),
        ],
      ),
    );
  }

  // ------------------------------- helpers ----------------------------------

  static DateTime _justDate(DateTime d) => DateTime(d.year, d.month, d.day);
  static bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  String _monthLabel(DateTime d) {
    const months = [
      'January','February','March','April','May','June',
      'July','August','September','October','November','December'
    ];
    return '${months[d.month - 1]} ${d.year}';
  }

  String _ymd(DateTime d) {
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year}-$m-$day';
  }

  String _fmtTime(DateTime d) {
    final h = d.hour; final m = d.minute.toString().padLeft(2, '0');
    final am = h < 12; final hh = (h % 12 == 0) ? 12 : (h % 12);
    return '$hh:$m ${am ? 'AM' : 'PM'}';
  }

  int _cmpTime(String a, String b) {
    int toMin(String t) {
      final parts = t.split(' '); final hm = parts[0].split(':'); final am = (parts[1].toUpperCase() == 'AM');
      int h = int.tryParse(hm[0]) ?? 0; final m = int.tryParse(hm[1]) ?? 0; h = (h % 12) + (am ? 0 : 12);
      return h * 60 + m;
    }
    return toMin(a).compareTo(toMin(b));
  }

  DateTime _mergeDateAndTime(DateTime day, String time) {
    final parts = time.split(' '); final hm = parts[0].split(':'); final am = (parts[1].toUpperCase() == 'AM');
    int h = int.tryParse(hm[0]) ?? 0; final m = int.tryParse(hm[1]) ?? 0; h = (h % 12) + (am ? 0 : 12);
    return DateTime(day.year, day.month, day.day, h, m);
  }

  static String _currencyPrefix(String cur) {
    switch (cur.toUpperCase()) { case 'USD': return '\$'; case 'PKR': return '₨ '; case 'EUR': return '€'; case 'GBP': return '£'; default: return ''; }
  }

  static String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (parts.isEmpty) return 'U'; if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }

  String _tzOffset() {
    final off = DateTime.now().timeZoneOffset;
    final sign = off.isNegative ? '-' : '+';
    final h = off.inHours.abs().toString().padLeft(2, '0');
    final m = (off.inMinutes.abs() % 60).toString().padLeft(2, '0');
    return 'GMT $sign$h:$m';
  }
}

extension<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}

class _HintCard extends StatelessWidget {
  const _HintCard({required this.text, this.icon});
  final String text; final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0, shape: _borderedShape(context),
      child: Padding(
        padding: const EdgeInsets.all(14.0),
        child: Row(children: [
          Icon(icon ?? Icons.info_outline_rounded, color: scheme.primary),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
        ]),
      ),
    );
  }
}

RoundedRectangleBorder _borderedShape(BuildContext context) => RoundedRectangleBorder(
  borderRadius: BorderRadius.circular(12),
  side: BorderSide(color: Theme.of(context).dividerColor.withOpacity(0.5)),
);

// ------------------------------- widgets ------------------------------------

class _DurationSegment extends StatelessWidget {
  const _DurationSegment({
    required this.selected,
    required this.onChanged,
    required this.altMinutes,
    this.showTwentyFive = true,
  });

  final int selected;
  final int altMinutes; // therapist default (usually 50)
  final bool showTwentyFive;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final items = <int>{ if (showTwentyFive) 25, altMinutes }.toList()..sort();
    return Container(
      decoration: BoxDecoration(
        color: c.surfaceVariant.withOpacity(.4),
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.all(6),
      child: Row(
        children: [
          for (final m in items) ...[
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => onChanged(m),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    color: (selected == m) ? c.surface : Colors.transparent,
                    border: Border.all(
                      color: (selected == m)
                          ? c.primary.withOpacity(.55)
                          : Colors.transparent,
                    ),
                    boxShadow: selected == m
                        ? [BoxShadow(color: c.primary.withOpacity(.08), blurRadius: 10, offset: const Offset(0,6))]
                        : const [],
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '$m min',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
            if (m != items.last) const SizedBox(width: 6),
          ],
        ],
      ),
    );
  }
}

class _DayPill extends StatelessWidget {
  const _DayPill({
    required this.date,
    required this.selected,
    required this.enabled,
    this.onTap,
  });

  final DateTime date;
  final bool selected;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;

    final dow = ['Sun','Mon','Tue','Wed','Thu','Fri','Sat'][date.weekday % 7];
    final day = date.day.toString();

    final Color bg = selected ? const Color(0xFFFF4FA2) /* Preply-ish pink */ : c.surface;
    final Color dotText = selected ? Colors.white : t.bodyMedium?.color ?? Colors.black87;
    final Color frame = c.outlineVariant.withOpacity(.7);

    return Opacity(
      opacity: enabled ? 1 : .45,
      child: GestureDetector(
        onTap: enabled ? onTap : null,
        child: Column(
          children: [
            Text(dow, style: t.labelSmall),
            const SizedBox(height: 6),
            Container(
              width: 54, height: 54,
              decoration: BoxDecoration(
                color: selected ? bg : Colors.transparent,
                borderRadius: BorderRadius.circular(27),
                border: Border.all(color: selected ? Colors.transparent : frame),
              ),
              alignment: Alignment.center,
              child: Text(day, style: t.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: dotText,
              )),
            ),
          ],
        ),
      ),
    );
  }
}

class _SlotGroups extends StatelessWidget {
  const _SlotGroups({
    required this.slots,
    required this.selected,
    required this.onPick,
  });

  final List<String> slots;
  final String? selected;
  final ValueChanged<String> onPick;

  Map<String, List<String>> _group() {
    int mins(String t) {
      final p = t.split(' ');
      final hm = p[0].split(':');
      final am = p[1].toUpperCase() == 'AM';
      int h = int.tryParse(hm[0]) ?? 0;
      final m = int.tryParse(hm[1]) ?? 0;
      h = (h % 12) + (am ? 0 : 12);
      return h * 60 + m;
    }

    final morning   = <String>[];
    final afternoon = <String>[];
    final evening   = <String>[];

    for (final s in slots) {
      final v = mins(s);
      if (v < 12*60) {
        morning.add(s);
      } else if (v < 18*60) {
        afternoon.add(s);
      } else {
        evening.add(s);
      }
    }
    return {
      'Morning'  : morning,
      'Afternoon': afternoon,
      'Evening'  : evening,
    };
  }

  @override
  Widget build(BuildContext context) {
    final groups = _group();
    final t = Theme.of(context).textTheme;

    Widget gridFor(List<String> list) {
      return LayoutBuilder(
        builder: (ctx, c) {
          final double gap = 8;
          final columns = c.maxWidth < 360 ? 1 : 2;
          final itemW = (c.maxWidth - gap) / columns;

          return Wrap(
            spacing: gap,
            runSpacing: 10,
            children: [
              for (final s in list)
                SizedBox(
                  width: itemW,
                  height: 48,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () => onPick(s),
                    child: Text(
                      s,
                      style: t.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      );
    }

    Widget section(String title, IconData icon, List<String> items) {
      if (items.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18),
              const SizedBox(width: 8),
              Text(title, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            ],
          ),
          const SizedBox(height: 10),
          gridFor(items),
          const SizedBox(height: 14),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        section('Morning', Icons.wb_sunny_outlined, groups['Morning']!),
        section('Afternoon', Icons.wb_sunny, groups['Afternoon']!),
        section('Evening', Icons.nightlight_round, groups['Evening']!),
      ],
    );
  }
}
