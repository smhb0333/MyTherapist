// lib/features/therapists/schedule_management_screen.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../models/schedule_model.dart';       // DayCfg, ScheduleV2, kDaysOfWeek, ApplyTarget
import '../../models/schedule_day_card.dart';    // DayCard widget
import '../../repositories/user_repository.dart';

class ScheduleManagementScreen extends StatefulWidget {
  const ScheduleManagementScreen({super.key});

  @override
  State<ScheduleManagementScreen> createState() => _ScheduleManagementScreenState();
}

class _ScheduleManagementScreenState extends State<ScheduleManagementScreen> {
  bool _loading = true;
  bool _saving = false;
  bool _dirty = false;

  // Model-backed state
  bool _accepting = true;
  String _tzName = DateTime.now().timeZoneName;
  final Map<String, DayCfg> _days = { for (final d in kDaysOfWeek) d: DayCfg.closed() };
  final List<DateTimeRange> _timeOff = [];
  String _focusedDay = 'Mon';

  // Quick setup controls
  int _quickStart = 9 * 60;
  int _quickEnd = 17 * 60;
  int _quickInterval = 60;
  ApplyTarget _quickTarget = ApplyTarget.weekdays; // <-- shared enum

  @override
  void initState() {
    super.initState();
    _load();
  }

  // -------- Firestore I/O (using model) --------
  Future<void> _load() async {
    try {
      final u = await UserRepository.instance.currentUser;
      if (!mounted || u == null || u.email.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('You are signed out. Please log in.')),
          );
          Navigator.of(context).pushNamedAndRemoveUntil('/login', (_) => false);
        }
        return;
      }
      final id = u.email.toLowerCase();
      final doc = await FirebaseFirestore.instance.collection('therapists').doc(id).get();
      final data = doc.data();

      if (data != null && data['scheduleV2'] is Map) {
        final sched = ScheduleV2.fromFirestore((data['scheduleV2'] as Map).cast<String, dynamic>());
        _accepting = sched.accepting;
        _tzName = sched.timezone;
        _days
          ..clear()
          ..addAll(sched.daySettings);
        _timeOff
          ..clear()
          ..addAll(sched.timeOff);
      } else {
        final initial = ScheduleV2.initial();
        _accepting = initial.accepting;
        _tzName = initial.timezone;
        _days
          ..clear()
          ..addAll(initial.daySettings);
      }
    } catch (_) {
      // keep defaults
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final u = await UserRepository.instance.currentUser;
      if (u == null || u.email.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('You are signed out. Please log in.')),
          );
          Navigator.of(context).pushNamedAndRemoveUntil('/login', (_) => false);
        }
        return;
      }

      final id = u.email.toLowerCase();
      final model = ScheduleV2(
        accepting: _accepting,
        timezone: _tzName,
        daySettings: Map<String, DayCfg>.from(_days),
        timeOff: List<DateTimeRange>.from(_timeOff),
      );

      await FirebaseFirestore.instance
          .collection('therapists')
          .doc(id)
          .set({'scheduleV2': model.toFirestore()}, SetOptions(merge: true));

      if (!mounted) return;
      _dirty = false;
      Navigator.pushNamedAndRemoveUntil(context, '/home', (_) => false);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Save failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // -------- Helpers --------
  String _fmtMins(int m) {
    final h = m ~/ 60, mm = m % 60;
    final tod = TimeOfDay(hour: h, minute: mm);
    final h12 = tod.hourOfPeriod == 0 ? 12 : tod.hourOfPeriod;
    final s = tod.period == DayPeriod.am ? 'AM' : 'PM';
    return '$h12:${mm.toString().padLeft(2, '0')} $s';
  }

  Future<int?> _pickMins(int initial) async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: initial ~/ 60, minute: initial % 60),
    );
    if (t == null) return null;
    return t.hour * 60 + t.minute;
  }

  List<int> _slotsPreview(DayCfg d) {
    if (!d.open || d.end <= d.start || d.interval < 5) return const [];
    final res = <int>[];
    var cur = d.start;
    while (cur + d.interval <= d.end) {
      res.add(cur);
      cur += d.interval;
    }
    return res;
  }

  String _ymd(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _addTimeOff() async {
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
      initialEntryMode: DatePickerEntryMode.calendarOnly,
    );
    if (range != null) {
      setState(() {
        _timeOff.add(range);
        _dirty = true;
      });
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

  void _applyQuick() {
    if (_quickEnd <= _quickStart) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('End must be after start')),
      );
      return;
    }
    setState(() {
      for (final d in kDaysOfWeek) {
        final apply = switch (_quickTarget) {
          ApplyTarget.selected => d == _focusedDay,
          ApplyTarget.weekdays => d != 'Sat' && d != 'Sun',
          ApplyTarget.weekend => d == 'Sat' || d == 'Sun',
          ApplyTarget.all => true,
        };
        if (apply) {
          _days[d] = DayCfg(open: true, start: _quickStart, end: _quickEnd, interval: _quickInterval);
        }
      }
      _dirty = true;
    });
  }

  // -------- Build --------
  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Schedule')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final theme = Theme.of(context);

    return WillPopScope(
      onWillPop: _confirmDiscardIfDirty,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Schedule'),
          actions: [
            TextButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Save'),
            ),
          ],
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Accepting + timezone
                Card(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                    child: Column(
                      children: [
                        SwitchListTile(
                          value: _accepting,
                          onChanged: (v) => setState(() { _accepting = v; _dirty = true; }),
                          title: const Text('Accepting new bookings'),
                          subtitle: const Text('Toggle to pause bookings temporarily'),
                        ),
                        const Divider(height: 4),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.public_rounded),
                          title: const Text('Timezone'),
                          subtitle: Text(_tzName),
                          trailing: const Text('Device based'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Quick setup
                Card(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Quick setup',
                            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.access_time),
                          label: Text('Start: ${_fmtMins(_quickStart)}'),
                          onPressed: () async {
                            final v = await _pickMins(_quickStart);
                            if (v != null) setState(() => _quickStart = v);
                          },
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.access_time),
                          label: Text('End: ${_fmtMins(_quickEnd)}'),
                          onPressed: () async {
                            final v = await _pickMins(_quickEnd);
                            if (v != null) setState(() => _quickEnd = v);
                          },
                        ),
                        const SizedBox(height: 8),
                        DropdownButtonFormField<int>(
                          value: _quickInterval,
                          items: const [
                            DropdownMenuItem(value: 15, child: Text('Every 15 min')),
                            DropdownMenuItem(value: 20, child: Text('Every 20 min')),
                            DropdownMenuItem(value: 25, child: Text('Every 25 min')),
                            DropdownMenuItem(value: 30, child: Text('Every 30 min')),
                            DropdownMenuItem(value: 45, child: Text('Every 45 min')),
                            DropdownMenuItem(value: 50, child: Text('Every 50 min')),
                            DropdownMenuItem(value: 60, child: Text('Every 60 min')),
                          ],
                          onChanged: (v) => setState(() => _quickInterval = v ?? _quickInterval),
                          decoration: const InputDecoration(labelText: 'Interval'),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ChoiceChip(
                              label: const Text('Weekdays'),
                              selected: _quickTarget == ApplyTarget.weekdays,
                              onSelected: (_) => setState(() => _quickTarget = ApplyTarget.weekdays),
                            ),
                            ChoiceChip(
                              label: const Text('Weekend'),
                              selected: _quickTarget == ApplyTarget.weekend,
                              onSelected: (_) => setState(() => _quickTarget = ApplyTarget.weekend),
                            ),
                            ChoiceChip(
                              label: const Text('All days'),
                              selected: _quickTarget == ApplyTarget.all,
                              onSelected: (_) => setState(() => _quickTarget = ApplyTarget.all),
                            ),
                            ChoiceChip(
                              label: Text('Selected: $_focusedDay'),
                              selected: _quickTarget == ApplyTarget.selected,
                              onSelected: (_) => setState(() => _quickTarget = ApplyTarget.selected),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        FilledButton.icon(
                          onPressed: _applyQuick,
                          icon: const Icon(Icons.auto_fix_high_rounded),
                          label: const Text('Apply'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Per-day cards
                Text('Weekly working hours',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                for (final d in kDaysOfWeek) ...[
                  DayCard(
                    day: d,
                    selected: _focusedDay == d,
                    cfg: _days[d]!,
                    onTap: () => setState(() => _focusedDay = d),
                    onToggle: (v) => setState(() { _days[d] = _days[d]!.copyWith(open: v); _dirty = true; }),
                    onPickStart: () async {
                      final v = await _pickMins(_days[d]!.start);
                      if (v == null) return;
                      if (v >= _days[d]!.end) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Start must be before end')),
                        );
                        return;
                      }
                      setState(() { _days[d] = _days[d]!.copyWith(start: v); _dirty = true; });
                    },
                    onPickEnd: () async {
                      final v = await _pickMins(_days[d]!.end);
                      if (v == null) return;
                      if (v <= _days[d]!.start) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('End must be after start')),
                        );
                        return;
                      }
                      setState(() { _days[d] = _days[d]!.copyWith(end: v); _dirty = true; });
                    },
                    onInterval: (iv) => setState(() { _days[d] = _days[d]!.copyWith(interval: iv); _dirty = true; }),
                    preview: _slotsPreview(_days[d]!),
                    fmt: _fmtMins,
                  ),
                  const SizedBox(height: 8),
                ],

                // Time off
                const SizedBox(height: 4),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.beach_access_rounded),
                            const SizedBox(width: 8),
                            Text('Time off / Vacation',
                                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                            const Spacer(),
                            OutlinedButton.icon(
                              onPressed: _addTimeOff,
                              icon: const Icon(Icons.add_rounded),
                              label: const Text('Add range'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (_timeOff.isEmpty)
                          const Text('No time off ranges added.')
                        else
                          ...List.generate(_timeOff.length, (i) {
                            final r = _timeOff[i];
                            return ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.event_busy_rounded),
                              title: Text('${_ymd(r.start)} → ${_ymd(r.end)}'),
                              trailing: IconButton(
                                tooltip: 'Remove',
                                onPressed: () => setState(() { _timeOff.removeAt(i); _dirty = true; }),
                                icon: const Icon(Icons.delete_outline_rounded),
                              ),
                            );
                          }),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      final ok = await _confirmDiscardIfDirty();
                      if (!ok) return;
                      if (!mounted) return;
                      Navigator.pushNamedAndRemoveUntil(context, '/home', (_) => false);
                    },
                    child: const Text('Skip for now'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.check_circle_rounded),
                    label: const Text('Save schedule'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
