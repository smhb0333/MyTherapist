// lib/features/chat/video_call_screen.dart
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show SystemChrome, SystemUiMode, DeviceOrientation;
import 'package:agora_rtc_engine/agora_rtc_engine.dart';

import '../../repositories/call_repository.dart';

const String kAgoraAppId = '534258d397d54ef3ba50901c63f24d48';

class VideoCallScreen extends StatefulWidget {
  const VideoCallScreen({super.key});
  @override
  State<VideoCallScreen> createState() => _VideoCallScreenState();
}

class _VideoCallScreenState extends State<VideoCallScreen>
    with TickerProviderStateMixin {
  String? _callId, _threadId, _otherUid, _otherName;
  String? _explicitChannelId; // args['agoraChannelId']
  String? _rtcToken; // required if your Agora project uses a certificate
  bool _ready = false;

  StreamSubscription? _sub;
  String _status = 'ringing';
  DateTime? _acceptedAt;
  Timer? _ticker;
  Duration _elapsed = Duration.zero;

  RtcEngine? _engine;
  bool _joined = false;
  int? _remoteUid;

  bool _micOn = true;
  bool _camOn = true;
  bool _speakerOn = true;
  bool _frontCamera = true;

  bool _controlsVisible = true;
  Timer? _controlsTimer;
  Offset _pipOffset = const Offset(16, 16);
  late final AnimationController _fadeControls;
  String _lastStatusNotified = '';
  bool _ending = false;

  String get _channelId => (_explicitChannelId ?? _callId ?? '').trim();

  @override
  void initState() {
    super.initState();
    _fadeControls =
        AnimationController(vsync: this, duration: const Duration(milliseconds: 180), value: 1);

    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final args = ModalRoute.of(context)?.settings.arguments as Map? ?? {};
      _callId   = (args['callId'] ?? '').toString();
      _threadId = (args['threadId'] ?? '').toString();
      _otherUid = (args['otherUid'] ?? '').toString();
      _otherName = (args['name'] ?? 'Video call').toString();
      _explicitChannelId = (args['agoraChannelId'] as String?)?.trim();
      _rtcToken = (args['rtcToken'] as String?)?.trim();

      if ((_rtcToken == null || _rtcToken!.isEmpty) &&
          _callId != null && _callId!.isNotEmpty) {
        try {
          final snap = await CallRepository.instance.fetchCall(_callId!);
          final m = snap.data();
          if (m != null && m['agora'] is Map) {
            final ag = Map<String, dynamic>.from(m['agora'] as Map);
            _rtcToken = (ag['token'] as String?)?.trim() ?? _rtcToken;
          }
        } catch (_) {}
      }

      setState(() => _ready = true);
      _watchCall();
      _scheduleAutoHideControls();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _ticker?.cancel();
    _controlsTimer?.cancel();
    _fadeControls.dispose();
    _leaveAgora();

    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);

    super.dispose();
  }

  void _watchCall() {
    final callId = _callId;
    if (callId == null || callId.isEmpty) return;

    Timer(const Duration(seconds: 50), () {
      CallRepository.instance.markMissedIfExpired(callId);
    });

    _sub = CallRepository.instance.watchCall(callId).listen((m) async {
      if (!mounted || m == null) return;

      final next = (m['status'] as String?) ?? 'ringing';
      if (next == _status && next == _lastStatusNotified) return;
      _lastStatusNotified = next;

      if (next != _status) setState(() => _status = next);

      if (next == 'accepted') {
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
        if (!_joined) await _joinAgora();
      } else if (next == 'ended' ||
          next == 'missed' ||
          next == 'declined' ||
          next == 'cancelled') {
        _ticker?.cancel();
        await _leaveAgora();
        Future.delayed(const Duration(milliseconds: 450), () {
          if (mounted) Navigator.maybePop(context);
        });
      }
    });
  }

  Future<void> _joinAgora() async {
    if (_engine != null || _channelId.isEmpty) return;

    final engine = createAgoraRtcEngine();
    await engine.initialize(RtcEngineContext(appId: kAgoraAppId));

    engine.registerEventHandler(RtcEngineEventHandler(
      onJoinChannelSuccess: (RtcConnection conn, int elapsed) async {
        setState(() => _joined = true);
        // Set loudspeaker AFTER join (pre-join can throw -3 on some devices)
        try {
          await engine.setEnableSpeakerphone(_speakerOn);
        } catch (_) {}
        // Respect current toggles
        await engine.muteLocalAudioStream(!_micOn);
        await engine.muteLocalVideoStream(!_camOn);
      },
      onLeaveChannel: (RtcConnection conn, RtcStats stats) {
        setState(() {
          _joined = false;
          _remoteUid = null;
        });
      },
      onUserJoined: (RtcConnection conn, int remoteUid, int elapsed) {
        setState(() => _remoteUid = remoteUid);
      },
      onUserOffline: (RtcConnection conn, int remoteUid, UserOfflineReasonType r) {
        setState(() => _remoteUid = null);
      },
      onError: (ErrorCodeType err, String msg) {
        debugPrint('Agora error: $err $msg');
      },
    ));

    await engine.enableAudio();
    await engine.enableVideo();
    await engine.startPreview();

    await engine.setVideoEncoderConfiguration(const VideoEncoderConfiguration(
      dimensions: VideoDimensions(width: 640, height: 360),
      frameRate: 15,
      bitrate: 0,
      orientationMode: OrientationMode.orientationModeAdaptive,
    ));

    final token = _rtcToken ?? '';
    await engine.joinChannel(
      token: token,
      channelId: _channelId,
      uid: 0,
      options: const ChannelMediaOptions(
        channelProfile: ChannelProfileType.channelProfileCommunication,
        clientRoleType: ClientRoleType.clientRoleBroadcaster,
        publishMicrophoneTrack: true,
        publishCameraTrack: true,
        autoSubscribeAudio: true,
        autoSubscribeVideo: true,
      ),
    );

    _engine = engine;
  }

  Future<void> _leaveAgora() async {
    try {
      if (_engine != null) {
        await _engine!.leaveChannel();
        await _engine!.stopPreview();
        await _engine!.release();
      }
    } catch (_) {}
    _engine = null;
    _joined = false;
    _remoteUid = null;
  }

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
    final displayName =
    (_otherName == null || _otherName!.trim().isEmpty) ? 'Video call' : _otherName!;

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
          ) ??
              false;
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
          child: LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth;
              final h = box.maxHeight;

              final pipW = w * 0.28;
              final pipH = pipW * (16 / 9);
              const safeInset = 12.0;

              void _updatePip(Offset delta) {
                setState(() {
                  var dx = _pipOffset.dx - delta.dx;
                  var dy = _pipOffset.dy - delta.dy;
                  dx = dx.clamp(safeInset, w - pipW - safeInset);
                  dy = dy.clamp(safeInset + 32, h - pipH - safeInset - 48);
                  _pipOffset = Offset(dx, dy);
                });
              }

              Widget _remoteView() {
                if (!isActive || _engine == null) {
                  return _placeholder(displayName, isActive);
                }
                if (_remoteUid == null) {
                  return _placeholder('Waiting for remote…', true);
                }
                return AgoraVideoView(
                  controller: VideoViewController.remote(
                    rtcEngine: _engine!,
                    canvas: VideoCanvas(uid: _remoteUid),
                    connection: RtcConnection(channelId: _channelId),
                  ),
                );
              }

              Widget _localPip() {
                if (_engine == null) {
                  return _pipBox(
                    child: const Center(
                      child: Text('Preview', style: TextStyle(color: Colors.white70)),
                    ),
                  );
                }
                return _pipBox(
                  child: AgoraVideoView(
                    controller: VideoViewController(
                      rtcEngine: _engine!,
                      canvas: const VideoCanvas(
                        uid: 0,
                        sourceType: VideoSourceType.videoSourceCamera,
                      ),
                    ),
                  ),
                );
              }

              return Stack(
                children: [
                  Positioned.fill(child: _remoteView()),
                  Positioned(
                    right: _pipOffset.dx,
                    bottom: _pipOffset.dy,
                    child: GestureDetector(
                      onPanUpdate: (d) => _updatePip(d.delta),
                      onDoubleTap: () async {
                        setState(() => _frontCamera = !_frontCamera);
                        await _engine?.switchCamera();
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        curve: Curves.easeOut,
                        width: pipW,
                        height: pipH,
                        child: _localPip(),
                      ),
                    ),
                  ),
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
                            Icon(isActive ? Icons.timer_rounded : Icons.wifi_calling_3_rounded,
                                size: 18, color: Colors.white),
                            const SizedBox(width: 8),
                            Text(statusText,
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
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
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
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
                                  await _engine?.muteLocalAudioStream(!_micOn);
                                  _scheduleAutoHideControls();
                                },
                              ),
                              _RoundToggle(
                                on: _camOn,
                                onIcon: Icons.videocam_rounded,
                                offIcon: Icons.videocam_off_rounded,
                                label: _camOn ? 'Camera on' : 'Camera off',
                                onTap: () async {
                                  setState(() => _camOn = !_camOn);
                                  await _engine?.muteLocalVideoStream(!_camOn);
                                  _scheduleAutoHideControls();
                                },
                              ),
                              _RoundToggle(
                                on: _speakerOn,
                                onIcon: Icons.volume_up_rounded,
                                offIcon: Icons.volume_off_rounded,
                                label: _speakerOn ? 'Speaker' : 'Muted',
                                onTap: () async {
                                  setState(() => _speakerOn = !_speakerOn);
                                  if (_joined) {
                                    await _engine?.setEnableSpeakerphone(_speakerOn);
                                  }
                                  _scheduleAutoHideControls();
                                },
                              ),
                              _RoundButton(
                                icon: Icons.cameraswitch_rounded,
                                label: _frontCamera ? 'Front' : 'Back',
                                color: Colors.white12,
                                fg: Colors.white,
                                onTap: () async {
                                  setState(() => _frontCamera = !_frontCamera);
                                  await _engine?.switchCamera();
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
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _placeholder(String title, bool showName) {
    final name = (_otherName == null || _otherName!.trim().isEmpty)
        ? 'Video call'
        : _otherName!;
    return Container(
      color: Colors.black,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(_status == 'accepted' ? Icons.videocam_rounded : Icons.ring_volume_rounded,
                size: 64, color: Colors.white54),
            const SizedBox(height: 10),
            Text(_status == 'accepted' ? 'Connected' : 'Calling…',
                style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: 4),
            Text(showName ? name : title,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 18)),
          ],
        ),
      ),
    );
  }

  Widget _pipBox({required Widget child}) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white24),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 10)],
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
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
    final onColor = Colors.white;
    final offBg = Colors.white12;
    return _RoundButton(
      icon: on ? onIcon : offIcon,
      label: label,
      color: on ? Colors.white24 : offBg,
      fg: on ? onColor : Colors.white70,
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
