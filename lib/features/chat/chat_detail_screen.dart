// lib/features/chat/chat_detail_screen.dart
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../../repositories/chat_repository.dart';
import '../../repositories/user_repository.dart';
import '../../repositories/call_repository.dart';
import '../../repositories/booking_repository.dart';

import '../../models/chat_models.dart';
import '../../models/user_model.dart';
import '../../models/booking_model.dart';

class ChatDetailScreen extends StatefulWidget {
  const ChatDetailScreen({super.key});

  @override
  State<ChatDetailScreen> createState() => _ChatDetailScreenState();
}

class _ChatDetailScreenState extends State<ChatDetailScreen> {
  // --- thread context ---
  String _threadId = '';
  String _otherUid = '';
  String _otherName = 'Chat';

  AppUser? _me;
  bool _isTherapist = false;
  bool _resolving = true;

  // --- UI controllers/state ---
  final _inputCtrl = TextEditingController();
  final _inputFocus = FocusNode();
  final _scroll = ScrollController();
  bool _canSend = false;

  // Subscriptions
  StreamSubscription? _readSub;
  StreamSubscription<List<BookingModel>>? _upSub;
  StreamSubscription<List<BookingModel>>? _pastSub;
  Timer? _ticker;

  // --- call gating state ---
  _CallPhase _phase = _CallPhase.none;
  BookingModel? _activeBooking;
  BookingModel? _nextBooking;
  BookingModel? _lastBooking;
  DateTime? _windowStartLocal;
  DateTime? _windowEndLocal;

  @override
  void initState() {
    super.initState();
    _inputCtrl.addListener(() {
      final next = _inputCtrl.text.trim().isNotEmpty;
      if (next != _canSend) setState(() => _canSend = next);
    });
    WidgetsBinding.instance.addPostFrameCallback((Duration t) => _bootstrapFromArgs());
  }

  @override
  void dispose() {
    _readSub?.cancel();
    _upSub?.cancel();
    _pastSub?.cancel();
    _ticker?.cancel();
    _inputCtrl.dispose();
    _inputFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ------------------------------
  // Bootstrap from route arguments
  // ------------------------------
  Future<void> _bootstrapFromArgs() async {
    final args = ModalRoute.of(context)?.settings.arguments as Map? ?? {};
    _threadId = (args['threadId'] ?? '').toString();
    _otherUid = (args['otherUid'] ?? '').toString();
    _otherName = (args['name'] ?? 'Chat').toString();

    final me = await UserRepository.instance.currentUser;
    if (!mounted) return;

    if (me == null) {
      Navigator.pushNamedAndRemoveUntil(context, '/login', (Route<dynamic> route) => false);
      return;
    }
    _me = me;
    _isTherapist = me.role == AppUserRole.therapist;

    // Derive deterministic thread id if not provided
    if (_threadId.isEmpty && _otherUid.isNotEmpty) {
      final userId = _isTherapist ? _otherUid : me.uid;
      final therapistId = _isTherapist ? me.uid : _otherUid;
      _threadId = _pairThreadIdLocal(userId, therapistId);

      // Ensure a thread exists (fire-and-forget)
      unawaited(ChatRepository.instance.ensureThreadForPair(
        userId: userId,
        therapistId: therapistId,
        userName: _isTherapist ? _otherName : me.name,
        therapistName: _isTherapist ? me.name : _otherName,
      ));
    }

    // Mark-as-read whenever new messages arrive
    _readSub = ChatRepository.instance.streamMessages(_threadId).listen((__msgs) {
      final uid = _me?.uid;
      if (uid != null && uid.isNotEmpty) {
        ChatRepository.instance.markThreadRead(threadId: _threadId, uid: uid);
      }
    });

    // Watch bookings for this pair
    _watchBookingWindows();

    // Tick to keep labels fresh
    _ticker = Timer.periodic(const Duration(seconds: 1), (Timer t) {
      if (!mounted) return;
      _recomputePhase(); // cheap on cached data
    });

    setState(() => _resolving = false);
  }

  // ------------------------------
  // Booking window gating
  // ------------------------------
  void _watchBookingWindows() {
    final me = _me!;
    _upSub = BookingRepository.instance
        .watchUpcoming(uid: me.uid, isTherapist: _isTherapist)
        .listen((up) => _recomputePhase(upcoming: up));

    _pastSub = BookingRepository.instance
        .watchPast(uid: me.uid, isTherapist: _isTherapist)
        .listen((past) => _recomputePhase(past: past));
  }

  List<BookingModel> _cacheUpcoming = const [];
  List<BookingModel> _cachePast = const [];

  void _recomputePhase({List<BookingModel>? upcoming, List<BookingModel>? past}) {
    if (upcoming != null) _cacheUpcoming = upcoming;
    if (past != null) _cachePast = past;

    if (_me == null || _otherUid.isEmpty) return;

    final patientId = _isTherapist ? _otherUid : _me!.uid;
    final therapistId = _isTherapist ? _me!.uid : _otherUid;

    final byId = <String, BookingModel>{};
    for (final b in [..._cacheUpcoming, ..._cachePast]) {
      if ((b.userId == patientId) && (b.therapistId == therapistId)) {
        byId[b.id] = b;
      }
    }
    final all = byId.values.toList();

    final now = DateTime.now();

    BookingModel? active;
    BookingModel? next;
    BookingModel? last;
    DateTime? winStart;
    DateTime? winEnd;

    for (final b in all) {
      if (b.status == BookingStatus.cancelled || b.status == BookingStatus.completed) continue;

      final start = _toLocal(b.startAt);
      final end = start.add(Duration(minutes: b.sessionMinutes));

      if ((now.isAfter(start) && now.isBefore(end)) || now.isAtSameMomentAs(start)) {
        active = b;
        winStart = start;
        winEnd = end;
        break;
      }
    }

    if (active == null) {
      final futures = all.where((b) {
        if (b.status == BookingStatus.cancelled || b.status == BookingStatus.completed) return false;
        final s = _toLocal(b.startAt);
        return s.isAfter(now) || s.isAtSameMomentAs(now);
      }).toList()
        ..sort((a, b) => _toLocal(a.startAt).compareTo(_toLocal(b.startAt)));
      if (futures.isNotEmpty) {
        next = futures.first;
        winStart = _toLocal(next.startAt);
        winEnd = winStart.add(Duration(minutes: next.sessionMinutes));
      }

      final pasts = all.where((b) {
        final e = _toLocal(b.startAt).add(Duration(minutes: b.sessionMinutes));
        return e.isBefore(now);
      }).toList()
        ..sort((a, b) => _toLocal(b.startAt)
            .add(Duration(minutes: b.sessionMinutes))
            .compareTo(_toLocal(a.startAt).add(Duration(minutes: a.sessionMinutes))));
      if (pasts.isNotEmpty) last = pasts.first;
    }

    _CallPhase nextPhase;
    if (active != null) {
      nextPhase = _CallPhase.active;
    } else if (next != null) {
      nextPhase = _CallPhase.future;
    } else if (last != null) {
      nextPhase = _CallPhase.expired;
    } else {
      nextPhase = _CallPhase.none;
    }

    final changed = nextPhase != _phase ||
        _activeBooking?.id != active?.id ||
        _nextBooking?.id != next?.id ||
        _lastBooking?.id != last?.id ||
        _windowStartLocal != winStart ||
        _windowEndLocal != winEnd;

    if (changed && mounted) {
      setState(() {
        _phase = nextPhase;
        _activeBooking = active;
        _nextBooking = next;
        _lastBooking = last;
        _windowStartLocal = winStart;
        _windowEndLocal = winEnd;
      });
    }
  }

  // ------------------------------
  // Calls (gated)
  // ------------------------------
  bool get _canCallNow => _phase == _CallPhase.active;

  Future<void> _startVoiceCall() async {
    if (!_canCallNow) return _showCallLocked();
    if (_me == null || _threadId.isEmpty || _otherUid.isEmpty) return;

    final callId = await CallRepository.instance.startCall(
      threadId: _threadId,
      callerId: _me!.uid,
      calleeId: _otherUid,
      video: false,
      callerName: _me!.name,
      calleeName: _otherName,
    );

    if (!mounted) return;
    Navigator.pushNamed(context, '/voice-call', arguments: {
      'callId': callId,
      'threadId': _threadId,
      'otherUid': _otherUid,
      'name': _otherName,
    });
  }

  Future<void> _startVideoCall() async {
    if (!_canCallNow) return _showCallLocked();
    if (_me == null || _threadId.isEmpty || _otherUid.isEmpty) return;

    final callId = await CallRepository.instance.startCall(
      threadId: _threadId,
      callerId: _me!.uid,
      calleeId: _otherUid,
      video: true,
      callerName: _me!.name,
      calleeName: _otherName,
    );

    if (!mounted) return;
    Navigator.pushNamed(context, '/video-call', arguments: {
      'callId': callId,
      'threadId': _threadId,
      'otherUid': _otherUid,
      'name': _otherName,
    });
  }

  void _showCallLocked() {
    final theme = Theme.of(context);
    final isPatient = !_isTherapist;
    final name = _otherName.trim().isEmpty ? 'therapist' : _otherName;

    String title;
    String body;
    Widget? primary;

    if (_phase == _CallPhase.future && _windowStartLocal != null && _nextBooking != null) {
      title = 'Not your scheduled time';
      final startStr = _fmtDateTime(_windowStartLocal!);
      final DateTime computedEnd =
          _windowEndLocal ?? _windowStartLocal!.add(Duration(minutes: _nextBooking!.sessionMinutes));
      final endStr = _fmtTime(computedEnd);
      body =
      'Your session with $name is scheduled for $startStr – $endStr.\n'
          'Calls will unlock at the start time.';
    } else if (_phase == _CallPhase.expired) {
      title = 'Session window closed';
      if (isPatient) {
        body = 'Your last session window has passed. To call again, please book the next available slot.';
        primary = FilledButton.icon(
          onPressed: () {
            Navigator.pop(context);
            Navigator.pushNamed(
              context,
              '/booking',
              arguments: {
                'therapistId': _isTherapist ? _me!.uid : _otherUid,
                'therapistName': _isTherapist ? _me!.name : _otherName,
              },
            );
          },
          icon: const Icon(Icons.schedule_rounded),
          label: const Text('Re-book session'),
        );
      } else {
        body = 'This session window has passed. The patient will need to book a new slot to enable calling.';
      }
    } else {
      title = 'Calls locked';
      body = 'Calls are only available during your scheduled session time.';
    }

    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetCtx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.lock_clock_rounded, size: 20),
                const SizedBox(width: 10),
                Expanded(child: Text(body)),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                if (primary != null) primary,
                if (primary != null) const SizedBox(width: 8),
                OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('OK')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------
  // Sending
  // ------------------------------
  Future<void> _send() async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty || _me == null || _threadId.isEmpty || _otherUid.isEmpty) return;

    await ChatRepository.instance.sendMessage(
      threadId: _threadId,
      senderId: _me!.uid,
      receiverId: _otherUid,
      text: text,
    );

    _inputCtrl.clear();
    _inputFocus.requestFocus();
  }

  // ------------------------------
  // Build
  // ------------------------------
  @override
  Widget build(BuildContext context) {
    final title = _otherName.isNotEmpty ? _otherName : 'Chat';

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            CircleAvatar(radius: 18, child: Text(_initials(_otherName))),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                overflow: TextOverflow.ellipsis,
                style:
                Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: _canCallNow ? 'Voice call' : 'Voice call (locked)',
            onPressed: _canCallNow ? _startVoiceCall : _showCallLocked,
            icon: Stack(
              alignment: Alignment.center,
              children: [
                Icon(Icons.phone_rounded,
                    color: _canCallNow
                        ? null
                        : Theme.of(context).colorScheme.onSurfaceVariant),
                if (!_canCallNow)
                  const Positioned(right: 0, bottom: 0, child: Icon(Icons.lock, size: 14)),
              ],
            ),
          ),
          IconButton(
            tooltip: _canCallNow ? 'Video call' : 'Video call (locked)',
            onPressed: _canCallNow ? _startVideoCall : _showCallLocked,
            icon: Stack(
              alignment: Alignment.center,
              children: [
                Icon(Icons.videocam_rounded,
                    color: _canCallNow
                        ? null
                        : Theme.of(context).colorScheme.onSurfaceVariant),
                if (!_canCallNow)
                  const Positioned(right: 0, bottom: 0, child: Icon(Icons.lock, size: 14)),
              ],
            ),
          ),
          PopupMenuButton<String>(
            itemBuilder: (ctx) => const [
              PopupMenuItem(value: 'view_profile', child: Text('View profile')),
              PopupMenuItem(value: 'mute', child: Text('Mute notifications')),
              PopupMenuItem(value: 'clear', child: Text('Clear chat')),
            ],
            onSelected: (v) {
              if (v == 'view_profile') {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Profile coming soon')),
                );
              }
            },
          ),
        ],
      ),
      body: (_resolving || _me == null)
          ? const Center(child: CircularProgressIndicator())
          : Column(
        children: [
          _ScheduleBanner(
            phase: _phase,
            start: _windowStartLocal,
            end: _windowEndLocal,
            otherName: _otherName,
            isTherapist: _isTherapist,
            onRebook: !_isTherapist
                ? () {
              Navigator.pushNamed(context, '/booking', arguments: {
                'therapistId': _isTherapist ? _me!.uid : _otherUid,
                'therapistName': _isTherapist ? _me!.name : _otherName,
              });
            }
                : null,
          ),
          const Divider(height: 0),
          Expanded(
            child: StreamBuilder<List<ChatMessage>>(
              stream: ChatRepository.instance.streamMessages(_threadId),
              builder: (context, snap) {
                final messages = snap.data ?? const <ChatMessage>[];
                final ascItems = _interleaveWithDateDividers(messages);
                final items = ascItems.reversed.toList();

                if (items.isEmpty) {
                  return const Center(child: Text('Say hi 👋'));
                }

                return ListView.builder(
                  controller: _scroll,
                  reverse: true,
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                  itemCount: items.length,
                  itemBuilder: (BuildContext itemCtx, int i) {
                    final it = items[i];
                    if (it is _DayDividerItem) {
                      return _DayDivider(label: it.label);
                    } else if (it is _MessageItem) {
                      final m = it.m;
                      final isMine = m.senderId == _me!.uid;
                      return _Bubble(
                        text: m.text,
                        isMine: isMine,
                        time: _fmtTime(m.sentAt),
                        onLongPress: () => _copyToClipboard(context, m.text),
                      );
                    }
                    return const SizedBox.shrink();
                  },
                );
              },
            ),
          ),
          const Divider(height: 0),
          _Composer(
            controller: _inputCtrl,
            focusNode: _inputFocus,
            canSend: _canSend,
            onSend: _send,
          ),
        ],
      ),
    );
  }

  // ---------- helpers ----------
  List<_ChatListItem> _interleaveWithDateDividers(List<ChatMessage> msgs) {
    if (msgs.isEmpty) return const [];
    final out = <_ChatListItem>[];

    DateTime? lastDay;
    for (final m in msgs) {
      final day = DateTime(m.sentAt.year, m.sentAt.month, m.sentAt.day);
      if (lastDay == null || day.difference(lastDay).inDays != 0) {
        out.add(_DayDividerItem(_friendlyDay(day)));
        lastDay = day;
      }
      out.add(_MessageItem(m));
    }
    return out;
  }

  String _friendlyDay(DateTime d) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final day = DateTime(d.year, d.month, d.day);
    if (day == today) return 'Today';
    if (day == yesterday) return 'Yesterday';
    final m = d.month.toString().padLeft(2, '0');
    final dd = d.day.toString().padLeft(2, '0');
    return '${d.year}-$m-$dd';
  }

  void _copyToClipboard(BuildContext context, String text) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Copied')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Copy failed: $e')),
      );
    }
  }

  DateTime _toLocal(DateTime d) => d.isUtc ? d.toLocal() : d;

  String _fmtTime(DateTime d) {
    final h = d.hour;
    final m = d.minute.toString().padLeft(2, '0');
    final ap = h < 12 ? 'AM' : 'PM';
    final hh = (h % 12 == 0) ? 12 : (h % 12);
    return '$hh:$m $ap';
  }

  String _fmtDateTime(DateTime d) {
    final y = d.year.toString();
    final mo = d.month.toString().padLeft(2, '0');
    final da = d.day.toString().padLeft(2, '0');
    return '$y-$mo-$da • ${_fmtTime(d)}';
  }

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (parts.isEmpty) return 'U';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }

  /// Same canonical id as the repository (lexicographic pair)
  String _pairThreadIdLocal(String a, String b) {
    final x = a.trim();
    final y = b.trim();
    return (x.compareTo(y) <= 0) ? 'pair_${x}_$y' : 'pair_${y}_$x';
  }
}

// ---------------- scheduling banner ----------------

enum _CallPhase { none, future, active, expired }

class _ScheduleBanner extends StatelessWidget {
  const _ScheduleBanner({
    required this.phase,
    required this.start,
    required this.end,
    required this.otherName,
    required this.isTherapist,
    this.onRebook,
  });

  final _CallPhase phase;
  final DateTime? start;
  final DateTime? end;
  final String otherName;
  final bool isTherapist;
  final VoidCallback? onRebook;

  @override
  Widget build(BuildContext context) {
    if (phase == _CallPhase.none && start == null) return const SizedBox.shrink();

    final cs = Theme.of(context).colorScheme;
    late final Color bg;
    late final IconData icon;
    late final String text;
    late final List<Widget> actions;

    String fmt(DateTime d) {
      final h = d.hour;
      final m = d.minute.toString().padLeft(2, '0');
      final ap = h < 12 ? 'AM' : 'PM';
      final hh = (h % 12 == 0) ? 12 : (h % 12);
      final y = d.year.toString();
      final mo = d.month.toString().padLeft(2, '0');
      final da = d.day.toString().padLeft(2, '0');
      return '$y-$mo-$da • $hh:$m $ap';
    }

    if (phase == _CallPhase.active && start != null && end != null) {
      bg = Colors.green.withOpacity(0.12);
      icon = Icons.wifi_calling_3_rounded;
      text = 'Session in progress — ends ${fmt(end!)}';
      actions = const [];
    } else if (phase == _CallPhase.future && start != null && end != null) {
      bg = Colors.blue.withOpacity(0.12);
      icon = Icons.lock_clock_rounded;
      text = 'Next session ${fmt(start!)} – ${_fmtOnlyTime(end!)} • calls unlock then';
      actions = const [];
    } else if (phase == _CallPhase.expired) {
      bg = Colors.orange.withOpacity(0.14);
      icon = Icons.schedule_outlined;
      final who = isTherapist ? 'patient' : otherName;
      text = isTherapist
          ? 'Session window ended — the patient must re-book for a new call'
          : 'Session window ended — re-book to call $who again';
      actions = [
        if (!isTherapist && onRebook != null)
          TextButton.icon(
            onPressed: onRebook,
            icon: const Icon(Icons.event_available_rounded),
            label: const Text('Re-book'),
          ),
      ];
    } else {
      bg = cs.surfaceVariant.withOpacity(.4);
      icon = Icons.info_outline_rounded;
      text = 'No upcoming session — calls are locked';
      actions = const [];
    }

    return Container(
      width: double.infinity,
      color: bg,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: cs.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          ...actions,
        ],
      ),
    );
  }

  static String _fmtOnlyTime(DateTime d) {
    final h = d.hour;
    final m = d.minute.toString().padLeft(2, '0');
    final ap = h < 12 ? 'AM' : 'PM';
    final hh = (h % 12 == 0) ? 12 : (h % 12);
    return '$hh:$m $ap';
  }
}

// ---------------- UI pieces ----------------

class _DayDivider extends StatelessWidget {
  const _DayDivider({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(child: Divider(color: scheme.outlineVariant)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              label,
              style:
              Theme.of(context).textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          Expanded(child: Divider(color: scheme.outlineVariant)),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.text,
    required this.isMine,
    required this.time,
    this.onLongPress,
  });

  final String text;
  final bool isMine;
  final String time;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bg = isMine ? cs.primaryContainer : cs.surfaceVariant;
    final fg = isMine ? cs.onPrimaryContainer : cs.onSurface;
    final align = isMine ? CrossAxisAlignment.end : CrossAxisAlignment.start;

    return Padding(
      padding: EdgeInsets.fromLTRB(isMine ? 72 : 8, 6, isMine ? 8 : 72, 6),
      child: Column(
        crossAxisAlignment: align,
        children: [
          GestureDetector(
            onLongPress: onLongPress,
            child: Container(
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(16),
                  topRight: const Radius.circular(16),
                  bottomLeft: Radius.circular(isMine ? 16 : 4),
                  bottomRight: Radius.circular(isMine ? 4 : 16),
                ),
              ),
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: SelectableText(
                text,
                style: TextStyle(color: fg, fontSize: 15),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(time, style: Theme.of(context).textTheme.labelSmall),
        ],
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.focusNode,
    required this.canSend,
    required this.onSend,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool canSend;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
        child: Row(
          children: [
            IconButton(
              tooltip: 'Attachment',
              onPressed: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Attachment picker coming soon')),
                );
              },
              icon: const Icon(Icons.attach_file_rounded),
            ),
            Expanded(
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                minLines: 1,
                maxLines: 6,
                textInputAction: TextInputAction.send,
                textCapitalization: TextCapitalization.sentences,
                scrollPadding: const EdgeInsets.only(bottom: 80),
                onSubmitted: (String value) { if (canSend) onSend(); },
                decoration: InputDecoration(
                  hintText: 'Type a message',
                  filled: true,
                  fillColor: scheme.surfaceVariant.withOpacity(.6),
                  contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(20),
                    borderSide: BorderSide(color: scheme.outlineVariant),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(20),
                    borderSide: BorderSide(color: scheme.primary.withOpacity(.6)),
                  ),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              onPressed: canSend ? onSend : null,
              icon: const Icon(Icons.send_rounded),
              tooltip: 'Send',
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- models for list interleave ----------------
abstract class _ChatListItem {}

class _DayDividerItem extends _ChatListItem {
  final String label;
  _DayDividerItem(this.label);
}

class _MessageItem extends _ChatListItem {
  final ChatMessage m;
  _MessageItem(this.m);
}
