import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_ringtone_player/flutter_ringtone_player.dart';

import '../../repositories/call_repository.dart';

class IncomingCallScreen extends StatefulWidget {
  const IncomingCallScreen({super.key});

  @override
  State<IncomingCallScreen> createState() => _IncomingCallScreenState();
}

class _IncomingCallScreenState extends State<IncomingCallScreen>
    with TickerProviderStateMixin {
  // 🔔 use an *instance*
  final FlutterRingtonePlayer _ringtone = FlutterRingtonePlayer();

  late final AnimationController _pulse;
  late final Animation<double> _pulseScale;
  late final Animation<double> _pulseOpacity;

  String _callId = '';
  String _threadId = '';
  String _callerId = '';
  String _callerName = 'Incoming call';
  String _type = 'voice'; // voice | video
  int _ttlSec = 45;

  StreamSubscription? _sub;
  bool _ending = false;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();
    _pulseScale = Tween<double>(begin: .9, end: 1.4)
        .animate(CurvedAnimation(parent: _pulse, curve: Curves.easeOut));
    _pulseOpacity = Tween<double>(begin: .35, end: 0)
        .animate(CurvedAnimation(parent: _pulse, curve: Curves.easeOut));

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final args = ModalRoute.of(context)?.settings.arguments as Map? ?? {};
      _callId = (args['callId'] ?? '').toString();
      _threadId = (args['threadId'] ?? '').toString();
      _callerId = (args['callerId'] ?? '').toString();
      _callerName = (args['callerName'] ?? 'Incoming call').toString();
      _type = (args['type'] ?? 'voice').toString();
      _ttlSec = (args['ttlSec'] as int?) ?? 45;

      if (_callId.isEmpty) {
        Navigator.maybePop(context);
        return;
      }

      // 🔔 Start ringtone loop (instance method)
      try {
        await _ringtone.play(
          android: AndroidSounds.ringtone,
          ios: IosSounds.electronic,
          looping: true,
          volume: 1.0,
          asAlarm: true,
        );
      } catch (_) {}

      // Auto-dismiss if the call ends / cancelled / missed
      _sub = CallRepository.instance.watchCall(_callId).listen((m) {
        if (!mounted || m == null) return;
        final status = (m['status'] as String?) ?? 'ringing';
        if (status == 'cancelled' ||
            status == 'declined' ||
            status == 'missed' ||
            status == 'ended') {
          _stopRing();
          Navigator.maybePop(context);
        }
      });

      // Best-effort timeout
      Timer(Duration(seconds: _ttlSec + 5), () {
        if (!mounted) return;
        _stopRing();
        Navigator.maybePop(context);
      });
    });
  }

  void _stopRing() {
    try {
      _ringtone.stop(); // instance method
    } catch (_) {}
  }

  @override
  void dispose() {
    _sub?.cancel();
    _pulse.dispose();
    _stopRing();
    super.dispose();
  }

  Future<void> _accept() async {
    if (_ending) return;
    _ending = true;
    _stopRing();
    try {
      await CallRepository.instance.acceptCall(_callId);
    } catch (_) {}
    if (!mounted) return;

    final route = _type == 'video' ? '/video-call' : '/voice-call';
    Navigator.pushReplacementNamed(context, route, arguments: {
      'callId': _callId,
      'threadId': _threadId,
      'otherUid': _callerId,
      'name': _callerName,
    });
  }

  Future<void> _decline() async {
    if (_ending) return;
    _ending = true;
    _stopRing();
    try {
      await CallRepository.instance.declineCall(_callId);
    } catch (_) {}
    if (!mounted) return;
    Navigator.maybePop(context);
  }

  @override
  Widget build(BuildContext context) {
    final name = _callerName.isEmpty ? 'Incoming call' : _callerName;
    final icon = _type == 'video' ? Icons.videocam_rounded : Icons.call_rounded;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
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
                        width: 190, height: 190,
                        decoration: const BoxDecoration(
                          color: Colors.white24, shape: BoxShape.circle,
                          boxShadow: [BoxShadow(color: Colors.black54, blurRadius: 12)],
                        ),
                      ),
                    ),
                  ),
                ),
                Container(
                  width: 160, height: 160,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white10,
                    border: Border.all(color: Colors.white24),
                    boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 10)],
                  ),
                  child: Center(child: Icon(icon, size: 56, color: Colors.white)),
                ),
                const SizedBox(height: 16),
                Text(
                  name,
                  style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 6),
                Text(_type == 'video' ? 'Video call' : 'Voice call',
                    style: const TextStyle(color: Colors.white70)),
              ],
            ),
          ),
          Positioned(
            left: 0, right: 0, bottom: 0,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                24, 24, 24, 24 + MediaQuery.of(context).padding.bottom,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _ActionButton(
                    color: Colors.red,
                    icon: Icons.call_end_rounded,
                    label: 'Decline',
                    onTap: _decline,
                  ),
                  _ActionButton(
                    color: Colors.green,
                    icon: _type == 'video' ? Icons.videocam_rounded : Icons.call_rounded,
                    label: 'Accept',
                    onTap: _accept,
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

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.color,
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final Color color;
  final IconData icon;
  final String label;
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
              padding: const EdgeInsets.all(18.0),
              child: Icon(icon, color: Colors.white),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(label, style: const TextStyle(color: Colors.white70)),
      ],
    );
  }
}
