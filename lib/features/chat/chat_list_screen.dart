// lib/features/chat/chat_list_screen.dart
import 'dart:async';
import 'package:flutter/material.dart';

import '../../repositories/chat_repository.dart';
import '../../repositories/user_repository.dart';
import '../../models/user_model.dart';
import '../../models/chat_models.dart';

class ChatListScreen extends StatefulWidget {
  const ChatListScreen({super.key});
  @override
  State<ChatListScreen> createState() => _ChatListScreenState();
}

class _ChatListScreenState extends State<ChatListScreen> {
  AppUser? _me;
  bool _isTherapist = false;
  bool _ready = false;

  // search
  final _searchCtrl = TextEditingController();
  String _q = '';
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _bootstrap();
    _searchCtrl.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.removeListener(_onSearchChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 180), () {
      if (!mounted) return;
      setState(() => _q = _searchCtrl.text.trim().toLowerCase());
    });
  }

  Future<void> _bootstrap() async {
    final me = await UserRepository.instance.currentUser;
    if (!mounted) return;
    if (me == null) {
      Navigator.pushNamedAndRemoveUntil(context, '/login', (_) => false);
      return;
    }
    setState(() {
      _me = me;
      _isTherapist = me.role == AppUserRole.therapist;
    });

    // Backfill once (best-effort) so all historic bookings have a canonical thread id.
    unawaited(ChatRepository.instance.backfillAllThreadsForUser(
      uid: me.uid,
      isTherapist: _isTherapist,
    ));

    if (mounted) setState(() => _ready = true);
  }

  String _timeLabel(DateTime d) {
    if (d.millisecondsSinceEpoch < DateTime(2000).millisecondsSinceEpoch) return '—';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dd = DateTime(d.year, d.month, d.day);
    if (dd == today) {
      final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
      final m = d.minute.toString().padLeft(2, '0');
      final sfx = d.hour < 12 ? 'AM' : 'PM';
      return '$h:$m $sfx';
    }
    final yesterday = today.subtract(const Duration(days: 1));
    if (dd == yesterday) return 'Yesterday';
    const wdays = ['Mon','Tue','Wed','Thu','Fri','Sat','Sun'];
    return wdays[d.weekday - 1];
  }

  // local deterministic pair key (no repo dependency)
  String _pairKey(String a, String b) {
    final x = a.trim();
    final y = b.trim();
    return (x.compareTo(y) <= 0) ? 'pair_${x}_$y' : 'pair_${y}_$x';
  }

  Future<void> _pullToRefresh() async {
    final me = _me;
    if (me == null) return;
    await ChatRepository.instance.backfillAllThreadsForUser(
      uid: me.uid,
      isTherapist: _isTherapist,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready || _me == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Chats')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final me = _me!;

    // Stream of IDs that have booked with me (keeps list relevant + faster)
    return StreamBuilder<Set<String>>(
      stream: ChatRepository.instance.streamBookedCounterparts(
        uid: me.uid,
        isTherapist: _isTherapist,
      ),
      builder: (context, bookedSnap) {
        final allowedCounterparts = bookedSnap.data ?? const <String>{};

        return StreamBuilder<List<ChatThread>>(
          stream: ChatRepository.instance.streamThreadsFor(me.uid),
          builder: (context, snap) {
            // base threads
            var threads = snap.data ?? const <ChatThread>[];

            // Keep only conversations with people I actually have (or had) bookings with
            threads = threads.where((t) {
              final otherId = _isTherapist ? t.userId : t.therapistId;
              return allowedCounterparts.isEmpty ? true : allowedCounterparts.contains(otherId);
            }).toList();

            // Dedupe to one chat per pair (always keep most recent)
            final byPair = <String, ChatThread>{};
            for (final t in threads) {
              final key = _pairKey(t.userId, t.therapistId);
              final cur = byPair[key];
              if (cur == null || t.lastMessageAt.isAfter(cur.lastMessageAt)) {
                byPair[key] = t;
              }
            }
            threads = byPair.values.toList()
              ..sort((a, b) => b.lastMessageAt.compareTo(a.lastMessageAt));

            // Search filter (client-side, super fast)
            if (_q.isNotEmpty) {
              threads = threads.where((t) {
                final name = (_isTherapist ? t.userName : t.therapistName).toLowerCase();
                final last = t.lastMessageText.toLowerCase();
                return name.contains(_q) || last.contains(_q);
              }).toList();
            }

            return Scaffold(
              appBar: AppBar(
                title: const Text('Chats'),
                actions: [
                  IconButton(
                    onPressed: () => Navigator.pushNamed(context, '/search'),
                    icon: const Icon(Icons.search_rounded),
                    tooltip: 'Search',
                  ),
                ],
              ),
              body: Column(
                children: [
                  // Lightweight inline search (optional to use)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                    child: TextField(
                      controller: _searchCtrl,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: 'Search name or last message…',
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
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: _pullToRefresh,
                      child: threads.isEmpty
                          ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24.0),
                          child: Text(
                            _isTherapist
                                ? 'No chats yet. Patients will appear here after a booking.'
                                : 'No chats yet. Book a therapist or start a chat from the therapist list.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                          : ListView.separated(
                        // smooth scrolling perf
                        cacheExtent: 800,
                        padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
                        itemCount: threads.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 6),
                        itemBuilder: (_, i) {
                          final t = threads[i];
                          final otherName = _isTherapist ? t.userName : t.therapistName;
                          final otherUid = _isTherapist ? t.userId : t.therapistId;
                          final unread = t.unreadFor.contains(me.uid);

                          final letter = (otherName.isNotEmpty
                              ? otherName.trim().split(' ').last[0]
                              : '?')
                              .toUpperCase();

                          return InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => Navigator.pushNamed(
                              context,
                              '/chat-detail',
                              arguments: {
                                'threadId': t.id,
                                'name': otherName,
                                'otherUid': otherUid,
                              },
                            ),
                            child: Container(
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.surface,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: Theme.of(context)
                                      .dividerColor
                                      .withOpacity(0.6),
                                ),
                              ),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              child: Row(
                                children: [
                                  CircleAvatar(
                                    radius: 22,
                                    child: Text(letter),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                otherName,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .titleMedium
                                                    ?.copyWith(fontWeight: FontWeight.w800),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Text(
                                              _timeLabel(t.lastMessageAt),
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .labelSmall
                                                  ?.copyWith(
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .onSurfaceVariant,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                t.lastMessageText.isNotEmpty
                                                    ? t.lastMessageText
                                                    : 'Start chatting…',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .bodyMedium
                                                    ?.copyWith(
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                                ),
                                              ),
                                            ),
                                            if (unread) ...[
                                              const SizedBox(width: 8),
                                              Container(
                                                width: 8,
                                                height: 8,
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: Theme.of(context).colorScheme.primary,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
              floatingActionButton: _isTherapist
                  ? FloatingActionButton(
                onPressed: () => Navigator.pushNamed(context, '/my-clients'),
                child: const Icon(Icons.group_rounded),
                tooltip: 'My clients',
              )
                  : FloatingActionButton(
                onPressed: () => Navigator.pushNamed(context, '/therapist-list'),
                child: const Icon(Icons.add_comment_rounded),
                tooltip: 'Start new chat',
              ),
            );
          },
        );
      },
    );
  }
}
