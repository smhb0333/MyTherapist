// lib/features/chat/voice_call_screen.dart
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemChrome, SystemUiMode;
import 'package:agora_rtc_engine/agora_rtc_engine.dart';

import '../../repositories/call_repository.dart';
import '../../repositories/user_repository.dart';

/// ------------ AGORA CONFIG ------------
/// App ID from your Agora project (safe on client)
const String kAgoraAppId = '534258d397d54ef3ba50901c63f24d48';

/// TEMP TOKEN + CHANNEL for quick testing (matches what you posted).
/// NOTE: This token is short-lived and tied to the *channel* below.
/// For production, generate a new token per call/channel on your server.
const String kDefaultAgoraChannel = 'mytherapist';
const String kDefaultTempToken =
    '007eJxTYEiUmnxicd29D4G8SZU3JQ0CFDLyWYPc5kZduBt+3utolLYCg6mxiZGpRYqxpXmKqUlqmnFSoqmBpYFhsplxmpFJionF+cjFGQ2BjAxXp5cwMjJAIIjPzZBbWZKRWpRYkFlcwsAAAMVOIVs=';

class VoiceCallScreen extends StatefulWidget {
  const VoiceCallScreen({super.key});
  @override
  State<VoiceCallScreen> createState() => _VoiceCallScreenState();
}

class _VoiceCallScreenState extends State<VoiceCallScreen>
    with TickerProviderStateMixin {
  // -------- Route args / call info
  String? _callId, _threadId, _otherUid, _otherName;
  bool _ready = false;

  // -------- Identity
  String? _myUid;
  String _myRole = 'caller';      // 'caller' or 'callee'
  String _remoteRole = 'callee';  // opposite of _myRole

  // -------- Call state
  StreamSubscription? _callSub;
  String _status = 'ringing'; // ringing | accepted | declined | cancelled | ended | missed
  DateTime? _acceptedAt;
  Timer? _ticker;
  Duration _elapsed = Duration.zero;

  // -------- Agora
  RtcEngine? _engine;
  bool _joined = false;
  bool _joining = false;
  String? _rtcToken;
  String? _agoraChannelId;

  // -------- UI toggles
  bool _micOn = true;
  bool _speakerOn = true;

  // -------- UI/UX
  bool _controlsVisible = true;
  Timer? _controlsTimer;
  late final AnimationController _fadeControls;

  late final AnimationController _pulse;
  late final Animation<double> _pulseScale;
  late final Animation<double> _pulseOpacity;

  bool _ending = false;
  String _lastStatusNotified = '';

  @override
  void initState() {
    super.initState();

    _fadeControls = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
      value: 1,
    );

    _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat();
    _pulseScale = Tween<double>(begin: 0.9, end: 1.4).animate(CurvedAnimation(parent: _pulse, curve: Curves.easeOut));
    _pulseOpacity = Tween<double>(begin: .35, end: 0).animate(CurvedAnimation(parent: _pulse, curve: Curves.easeOut));

    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final args = ModalRoute.of(context)?.settings.arguments as Map? ?? {};
      _callId   = (args['callId'] ?? '').toString();
      _threadId = (args['threadId'] ?? '').toString();
      _otherUid = (args['otherUid'] ?? '').toString();
      _otherName = (args['name'] ?? 'Call').toString();

      // Allow passing channel/token via args; otherwise use your defaults so it just works.
      _agoraChannelId = (args['agoraChannelId'] as String?)?.trim();
      _rtcToken = (args['rtcToken'] as String?)?.trim();

      final me = await UserRepository.instance.currentUser;
      _myUid = me?.uid;

      // Determine role + optionally pull token from Firestore
      if ((_callId ?? '').isNotEmpty && _myUid != null) {
        final snap = await CallRepository.instance.fetchCall(_callId!);
        final m = snap.data();
        if (m != null) {
          final callerId = (m['callerId'] ?? '') as String;
          _myRole = (callerId == _myUid) ? 'caller' : 'callee';
          _remoteRole = (_myRole == 'caller') ? 'callee' : 'caller';

          if ((_rtcToken == null || _rtcToken!.isEmpty) && m['agora'] is Map) {
            final ag = Map<String, dynamic>.from(m['agora'] as Map);
            _rtcToken = (ag['token'] as String?)?.trim();
          }
          if ((_agoraChannelId == null || _agoraChannelId!.isEmpty) && m['agora'] is Map) {
            final ag = Map<String, dynamic>.from(m['agora'] as Map);
            _agoraChannelId = (ag['channelId'] as String?)?.trim();
          }
        }
      }

      // Fallbacks so it runs out of the box with your posted token
      _agoraChannelId ??= kDefaultAgoraChannel;
      _rtcToken ??= kDefaultTempToken;

      setState(() => _ready = true);
      _watchCall();
      _scheduleAutoHideControls();
    });
  }

  @override
  void dispose() {
    _callSub?.cancel();
    _ticker?.cancel();
    _controlsTimer?.cancel();
    _fadeControls.dispose();
    _pulse.dispose();
    _leaveAgora();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  // -------------------- Call state handling --------------------
  void _watchCall() {
    final callId = _callId;
    if (callId == null || callId.isEmpty) return;

    Timer(const Duration(seconds: 50), () {
      CallRepository.instance.markMissedIfExpired(callId);
    });

    _callSub = CallRepository.instance.watchCall(callId).listen((m) async {
      if (!mounted || m == null) return;

      final next = (m['status'] as String?) ?? 'ringing';
      if (next == _status && next == _lastStatusNotified) return;
      _lastStatusNotified = next;

      if (next != _status) setState(() => _status = next);

      if (next == 'accepted') {
        if (!_joined && !_joining) await _joinAgora();
        if (_acceptedAt == null) {
          final ts = m['acceptedAt'];
          _acceptedAt = (ts is Timestamp) ? ts.toDate() : DateTime.now();
          _ticker?.cancel();
          _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
            if (!mounted) return;
            final base = _acceptedAt ?? DateTime.now();
            setState(() => _elapsed = DateTime.now().difference(base));
          });
        }
      } else if (next == 'declined' || next == 'cancelled' || next == 'ended' || next == 'missed') {
        _ticker?.cancel();
        await _leaveAgora();
        Future.delayed(const Duration(milliseconds: 450), () {
          if (mounted) Navigator.maybePop(context);
        });
      }
    });
  }

  // -------------------- Agora setup/teardown --------------------
  Future<void> _joinAgora() async {
    if (_engine != null || _joining) return;
    _joining = true;

    try {
      final engine = createAgoraRtcEngine();
      await engine.initialize(RtcEngineContext(appId: kAgoraAppId));

      engine.registerEventHandler(RtcEngineEventHandler(
        onJoinChannelSuccess: (RtcConnection conn, int elapsed) async {
          debugPrint('Agora: joined ${conn.channelId} uid=${conn.localUid}');
          setState(() => _joined = true);

          // Engine is ready now: apply audio route and mic state safely
          await _applyAudioRoute();
          if (!_micOn) {
            try { await engine.muteLocalAudioStream(true); } catch (_) {}
          }
        },
        onLeaveChannel: (RtcConnection conn, RtcStats stats) {
          debugPrint('Agora: left ${conn.channelId}');
          setState(() => _joined = false);
        },
        onUserJoined: (RtcConnection conn, int remoteUid, int elapsed) {
          debugPrint('Agora: remote user joined: $remoteUid');
        },
        onUserOffline: (RtcConnection conn, int remoteUid, UserOfflineReasonType r) {
          debugPrint('Agora: remote user offline: $remoteUid reason=$r');
        },
        onError: (ErrorCodeType err, String msg) {
          debugPrint('Agora error: $err $msg');
        },
      ));

      await engine.setChannelProfile(ChannelProfileType.channelProfileCommunication);
      await engine.setClientRole(role: ClientRoleType.clientRoleBroadcaster);
      await engine.enableAudio();

      // Join with channel/token. IMPORTANT: token must be generated for THIS channel.
      final channelId = (_agoraChannelId ?? kDefaultAgoraChannel).trim();
      final token = (_rtcToken ?? '').trim();

      await engine.joinChannel(
        token: token,
        channelId: channelId,
        uid: 0,
        options: const ChannelMediaOptions(
          clientRoleType: ClientRoleType.clientRoleBroadcaster,
          channelProfile: ChannelProfileType.channelProfileCommunication,
        ),
      );

      _engine = engine;
    } finally {
      _joining = false;
    }
  }

  Future<void> _applyAudioRoute() async {
    final e = _engine;
    if (e == null) return;
    try {
      await e.setEnableSpeakerphone(_speakerOn);
    } on AgoraRtcException catch (ex) {
      // -3 = not ready; retry once
      if (ex.code == -3) {
        await Future.delayed(const Duration(milliseconds: 250));
        try { await e.setEnableSpeakerphone(_speakerOn); } catch (_) {}
      }
    } catch (_) {}
  }

  Future<void> _leaveAgora() async {
    try {
      if (_engine != null) {
        await _engine!.leaveChannel();
        await _engine!.release();
      }
    } catch (_) {}
    _engine = null;
    _joined = false;
  }

  // -------------------- Hang up --------------------
  Future<void> _hangUp() async {
    if (_ending) return;
    _ending = true;

    final callId = _callId;
    if (callId == null || callId.isEmpty) {
      if (mounted) Navigator.pop(context);
      return;
    }
    try {
      if (_status == 'ringing') {
        await CallRepository.instance.cancelCall(callId);
      } else {
        await CallRepository.instance.endCall(callId);
      }
    } catch (_) {}
    if (!mounted) return;
    Navigator.pop(context);
  }

  // -------------------- Controls visibility --------------------
  void _toggleControls() {
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) {
      _fadeControls.forward();
      _scheduleAutoHideControls();
    } else {
      _fadeControls.reverse();
      _controlsTimer?.cancel();
    }
  }

  void _scheduleAutoHideControls() {
    _controlsTimer?.cancel();
    _controlsTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      setState(() => _controlsVisible = false);
      _fadeControls.reverse();
    });
  }

  // -------------------- UI helpers --------------------
  String _fmtDur(Duration d) {
    final mm = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final ss = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    final hh = d.inHours;
    return hh > 0 ? '$hh:$mm:$ss' : '$mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(child: CircularProgressIndicator(color: Colors.white)),
      );
    }

    final isActive = _status == 'accepted' && _joined;
    final statusText = isActive ? _fmtDur(_elapsed) : _status.toUpperCase();
    final displayName = (_otherName == null || _otherName!.trim().isEmpty) ? 'Call' : _otherName!;

    return WillPopScope(
      onWillPop: () async {
        if (_status == 'accepted') {
          final ok = await showDialog<bool>(
            context: context,
            builder: (_) => AlertDialog(
              title: const Text('End call?'),
              content: const Text('Are you sure you want to hang up?'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Stay')),
                FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('End call')),
              ],
            ),
          ) ?? false;
          if (ok) await _hangUp();
          return false;
        }
        await _hangUp();
        return false;
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggleControls,
          child: Stack(
            children: [
              // Background gradient
              Positioned.fill(
                child: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft, end: Alignment.bottomRight,
                      colors: [Color(0xFF0F0F12), Color(0xFF1A1C22)],
                    ),
                  ),
                ),
              ),

              // Center avatar + labels
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedBuilder(
                      animation: _pulse,
                      builder: (_, __) => Transform.scale(
                        scale: _pulseScale.value,
                        child: Opacity(
                          opacity: _pulseOpacity.value,
                          child: Container(
                            width: 168, height: 168,
                            decoration: const BoxDecoration(
                              color: Colors.white24, shape: BoxShape.circle,
                              boxShadow: [BoxShadow(color: Colors.black54, blurRadius: 12)],
                            ),
                          ),
                        ),
                      ),
                    ),
                    Container(
                      width: 140, height: 140,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white10,
                        border: Border.all(color: Colors.white24),
                        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 10)],
                      ),
                      child: Center(
                        child: Text(
                          _initials(displayName),
                          style: const TextStyle(
                            color: Colors.white, fontSize: 42, fontWeight: FontWeight.w800, letterSpacing: 1.2,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(displayName, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Text(isActive ? 'Connected' : 'Calling…', style: const TextStyle(color: Colors.white70)),
                  ],
                ),
              ),

              // Top status pill
              Positioned(
                top: MediaQuery.of(context).padding.top + 10,
                left: 12,
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 180),
                  opacity: _controlsVisible ? 1 : 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(.12),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(isActive ? Icons.timer_rounded : Icons.wifi_calling_3_rounded, size: 18, color: Colors.white),
                        const SizedBox(width: 8),
                        Text(statusText, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                ),
              ),

              // Bottom control dock
              Positioned(
                left: 0, right: 0, bottom: 0,
                child: IgnorePointer(
                  ignoring: !_controlsVisible,
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 180),
                    opacity: _controlsVisible ? 1 : 0,
                    child: Container(
                      padding: EdgeInsets.fromLTRB(
                        16, 16, 16, 16 + MediaQuery.of(context).padding.bottom,
                      ),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter, end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Colors.black54, Colors.black87],
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          _RoundToggle(
                            on: _micOn,
                            onIcon: Icons.mic_rounded,
                            offIcon: Icons.mic_off_rounded,
                            label: _micOn ? 'Mic on' : 'Mic off',
                            onTap: () async {
                              setState(() => _micOn = !_micOn);
                              try { await _engine?.muteLocalAudioStream(!_micOn); } catch (_) {}
                              _scheduleAutoHideControls();
                            },
                          ),
                          _RoundToggle(
                            on: _speakerOn,
                            onIcon: Icons.volume_up_rounded,
                            offIcon: Icons.volume_off_rounded,
                            label: _speakerOn ? 'Speaker' : 'Earpiece',
                            onTap: () async {
                              setState(() => _speakerOn = !_speakerOn);
                              await _applyAudioRoute(); // safe (retries if needed)
                              _scheduleAutoHideControls();
                            },
                          ),
                          _RoundButton(
                            icon: Icons.call_end_rounded,
                            label: 'End',
                            color: Colors.red,
                            fg: Colors.white,
                            onTap: _hangUp,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoundToggle extends StatelessWidget {
  const _RoundToggle({
    required this.on,
    required this.onIcon,
    required this.offIcon,
    required this.label,
    required this.onTap,
  });
  final bool on;
  final IconData onIcon;
  final IconData offIcon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _RoundButton(
      icon: on ? onIcon : offIcon,
      label: label,
      color: on ? Colors.white24 : Colors.white12,
      fg: on ? Colors.white : Colors.white70,
      onTap: onTap,
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.fg,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final Color color;
  final Color fg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Ink(
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(14.0),
              child: Icon(icon, color: fg),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
      ],
    );
  }
}

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
  if (parts.isEmpty) return 'U';
  if (parts.length == 1) return parts.first[0].toUpperCase();
  return (parts.first[0] + parts.last[0]).toUpperCase();
}
