// lib/features/therapists/my_clients_screen.dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../../repositories/user_repository.dart';
import '../../repositories/chat_repository.dart';
import '../../repositories/call_repository.dart';
import '../../models/user_model.dart';

class MyClientsScreen extends StatefulWidget {
  const MyClientsScreen({super.key});

  @override
  State<MyClientsScreen> createState() => _MyClientsScreenState();
}

class _MyClientsScreenState extends State<MyClientsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tab;
  final _searchCtrl = TextEditingController();

  AppUser? _me;
  bool _loading = true;
  String? _err;

  // search
  String _q = '';
  Timer? _debounce;

  // live data
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _sub;
  List<_ClientRow> _clients = const [];

  // cache for “ensureThreadForPair” so we don’t spam Firestore
  final _ensuredThreadFor = <String>{};

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 2, vsync: this);
    _searchCtrl.addListener(_onSearchChanged);
    _bootstrap();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.removeListener(_onSearchChanged);
    _searchCtrl.dispose();
    _tab.dispose();
    _sub?.cancel();
    super.dispose();
  }

  void _onSearchChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 160), () {
      if (!mounted) return;
      setState(() => _q = _searchCtrl.text.trim().toLowerCase());
    });
  }

  Future<void> _bootstrap() async {
    setState(() {
      _loading = true;
      _err = null;
    });

    try {
      final me = await UserRepository.instance.currentUser;
      if (!mounted) return;
      if (me == null || me.role != AppUserRole.therapist) {
        setState(() {
          _err = 'Therapist account required.';
          _loading = false;
        });
        return;
      }
      _me = me;

      // Equality-only stream (no composite index required). We sort client-side.
      _sub = FirebaseFirestore.instance
          .collection('bookings')
          .where('therapistId', isEqualTo: me.uid)
          .snapshots()
          .listen(_onBookingsSnapshot, onError: (e) {
        if (mounted) {
          setState(() {
            _err = 'Failed to load: $e';
            _loading = false;
          });
        }
      });

      setState(() => _loading = false);
    } catch (e) {
      setState(() {
        _err = 'Failed to load clients: $e';
        _loading = false;
      });
    }
  }

  void _onBookingsSnapshot(QuerySnapshot<Map<String, dynamic>> snap) {
    final now = DateTime.now();
    final byUser = <String, _ClientRow>{};

    for (final d in snap.docs) {
      final m = d.data();

      final uid = (m['userId'] as String?)?.trim();
      if (uid == null || uid.isEmpty) continue;

      final name = (m['userName'] as String?)?.trim().isNotEmpty == true
          ? (m['userName'] as String).trim()
          : 'Patient';

      // timestamp normalization
      DateTime? _ts(dynamic v) =>
          v is Timestamp ? v.toDate() : (v is DateTime ? v : null);
      final startAt = _ts(m['startAt']) ??
          _composeFromSlot(m['date'] as String?, m['time'] as String?) ??
          DateTime.fromMillisecondsSinceEpoch(0);

      final status = (m['status'] as String?)?.toLowerCase() ?? 'scheduled';
      final isPast = startAt.isBefore(now);
      final isDone = status == 'completed' || status == 'cancelled';

      final cur = byUser[uid] ??
          _ClientRow(uid: uid, name: name, lastAt: null, nextAt: null);

      if (!isPast && !isDone) {
        // Candidate for NEXT (nearest future)
        final next = cur.nextAt;
        if (next == null || startAt.isBefore(next)) {
          byUser[uid] = cur.copyWith(name: name, nextAt: startAt);
        } else {
          byUser[uid] = cur.copyWith(name: name);
        }
      } else {
        // Candidate for LAST (most recent past)
        final last = cur.lastAt;
        if (last == null || startAt.isAfter(last)) {
          byUser[uid] = cur.copyWith(name: name, lastAt: startAt);
        } else {
          byUser[uid] = cur.copyWith(name: name);
        }
      }
    }

    var list = byUser.values.toList()
      ..sort((a, b) {
        // Sort by: upcoming first (nearest first), then by most recent past
        final aKey = a.nextAt ?? a.lastAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final bKey = b.nextAt ?? b.lastAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        // Upcoming should rank above past: if only one has nextAt, that one wins.
        if (a.nextAt != null && b.nextAt == null) return -1;
        if (a.nextAt == null && b.nextAt != null) return 1;
        // Otherwise, most imminent first for upcoming; most recent first for past.
        return (a.nextAt != null)
            ? aKey.compareTo(bKey) // smaller (sooner) first
            : bKey.compareTo(aKey); // larger (more recent) first
      });

    // Search filter (name only; fast)
    final q = _q;
    if (q.isNotEmpty) {
      list = list.where((c) => c.name.toLowerCase().contains(q)).toList();
    }

    if (mounted) {
      setState(() => _clients = list);
    }
  }

  Future<void> _openChat(_ClientRow c) async {
    if (_me == null) return;
    final threadId = _pairThreadIdLocal(c.uid, _me!.uid);

    // Ensure thread once per client (non-blocking)
    if (_ensuredThreadFor.add(c.uid)) {
      unawaited(ChatRepository.instance.ensureThreadForPair(
        userId: c.uid,
        therapistId: _me!.uid,
        userName: c.name,
        therapistName: _me!.name,
      ));
    }

    if (!mounted) return;
    Navigator.pushNamed(context, '/chat-detail', arguments: {
      'threadId': threadId,
      'name': c.name,
      'otherUid': c.uid,
    });
  }

  Future<void> _startVoiceCall(_ClientRow c) async {
    if (_me == null) return;
    final threadId = _pairThreadIdLocal(c.uid, _me!.uid);

    if (_ensuredThreadFor.add(c.uid)) {
      unawaited(ChatRepository.instance.ensureThreadForPair(
        userId: c.uid,
        therapistId: _me!.uid,
        userName: c.name,
        therapistName: _me!.name,
      ));
    }

    final callId = await CallRepository.instance.startCall(
      threadId: threadId,
      callerId: _me!.uid,
      calleeId: c.uid,
      video: false,
    );
    if (!mounted) return;
    Navigator.pushNamed(context, '/voice-call', arguments: {
      'callId': callId,
      'threadId': threadId,
      'otherUid': c.uid,
      'name': c.name,
    });
  }

  List<_ClientRow> get _clientsWithUpcoming =>
      _clients.where((e) => e.nextAt != null).toList();
  List<_ClientRow> get _clientsPastOnly =>
      _clients.where((e) => e.nextAt == null).toList();

  Future<void> _pullToRefresh() async {
    final me = _me;
    if (me == null) return;
    // Best-effort backfill so chat threads exist for every patient
    await ChatRepository.instance.backfillAllThreadsForUser(
      uid: me.uid,
      isTherapist: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final loading = _loading;
    final err = _err;

    return Scaffold(
      appBar: AppBar(
        title: const Text('My clients'),
        bottom: TabBar(
          controller: _tab,
          tabs: const [
            Tab(text: 'Upcoming'),
            Tab(text: 'Past'),
          ],
        ),
      ),
      body: Column(
        children: [
          // Search
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _searchCtrl,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search clients…',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _q.isEmpty
                    ? null
                    : IconButton(
                  onPressed: () => _searchCtrl.clear(),
                  icon: const Icon(Icons.clear_rounded),
                ),
                isDense: true,
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          const Divider(height: 0),

          // Content
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : (err != null)
                ? Center(child: Text(err))
                : RefreshIndicator(
              onRefresh: _pullToRefresh,
              child: TabBarView(
                controller: _tab,
                children: [
                  _ClientList(
                    items: _clientsWithUpcoming,
                    emptyText:
                    'No upcoming sessions. New bookings will appear here.',
                    onChat: _openChat,
                    onVoice: _startVoiceCall,
                  ),
                  _ClientList(
                    items: _clientsPastOnly,
                    emptyText:
                    'No past-only clients yet. Completed sessions will appear here.',
                    onChat: _openChat,
                    onVoice: _startVoiceCall,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ClientList extends StatelessWidget {
  const _ClientList({
    required this.items,
    required this.emptyText,
    required this.onChat,
    required this.onVoice,
  });

  final List<_ClientRow> items;
  final String emptyText;
  final void Function(_ClientRow) onChat;
  final void Function(_ClientRow) onVoice;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(emptyText, textAlign: TextAlign.center),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
      cacheExtent: 800,
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (_, i) {
        final c = items[i];
        final initials = _initials(c.name);
        final subtitleParts = <String>[];
        if (c.nextAt != null) {
          subtitleParts.add('Next: ${_fmtYmd(c.nextAt!)} • ${_prettyTime(c.nextAt!)}');
        }
        if (c.lastAt != null) {
          subtitleParts.add('Last: ${_fmtYmd(c.lastAt!)} • ${_prettyTime(c.lastAt!)}');
        }
        final subtitle = subtitleParts.join('   ');

        return InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => onChat(c),
          child: Container(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: Theme.of(context).dividerColor.withOpacity(0.6),
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                CircleAvatar(radius: 22, child: Text(initials)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      if (subtitle.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    IconButton.filledTonal(
                      tooltip: 'Voice call',
                      onPressed: () => onVoice(c),
                      icon: const Icon(Icons.phone_rounded),
                    ),
                    FilledButton.icon(
                      onPressed: () => onChat(c),
                      icon: const Icon(Icons.chat_bubble_rounded, size: 18),
                      label: const Text('Chat'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ClientRow {
  final String uid;
  final String name;
  final DateTime? lastAt; // most recent completed/past
  final DateTime? nextAt; // nearest future

  const _ClientRow({
    required this.uid,
    required this.name,
    required this.lastAt,
    required this.nextAt,
  });

  _ClientRow copyWith({
    String? uid,
    String? name,
    DateTime? lastAt,
    DateTime? nextAt,
  }) {
    return _ClientRow(
      uid: uid ?? this.uid,
      name: name ?? this.name,
      lastAt: lastAt ?? this.lastAt,
      nextAt: nextAt ?? this.nextAt,
    );
  }
}

// ------------------------ local helpers ------------------------

DateTime? _composeFromSlot(String? date, String? time) {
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

String _pairThreadIdLocal(String a, String b) {
  final x = a.trim();
  final y = b.trim();
  return (x.compareTo(y) <= 0) ? 'pair_${x}_$y' : 'pair_${y}_$x';
}

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
  if (parts.isEmpty) return 'U';
  if (parts.length == 1) return parts.first[0].toUpperCase();
  return (parts.first[0] + parts.last[0]).toUpperCase();
}

String _fmtYmd(DateTime d) {
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '${d.year}-$m-$day';
}

String _prettyTime(DateTime d) {
  final h = d.hour;
  final m = d.minute.toString().padLeft(2, '0');
  final ap = h < 12 ? 'AM' : 'PM';
  final hh = (h % 12 == 0) ? 12 : (h % 12);
  return '$hh:$m $ap';
}
