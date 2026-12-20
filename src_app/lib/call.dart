import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;

import 'common.dart';
import 'config.dart';

String fmtDur(int s) {
  final m = (s ~/ 60).toString().padLeft(2, '0');
  final r = (s % 60).toString().padLeft(2, '0');
  return '$m:$r';
}

Map<String, dynamic> iceConfig() => {
      'iceServers': [
        {
          'urls': [
            'stun:stun.l.google.com:19302',
            'stun:stun1.l.google.com:19302'
          ]
        },
        if (turnUrl.isNotEmpty)
          {'urls': [turnUrl], 'username': turnUser, 'credential': turnPass},
      ],
      'sdpSemantics': 'unified-plan',
    };

Future<void> sendSignal(
    String toId, String callId, String kind, Map<String, dynamic> payload) async {
  try {
    await sb.from('call_signals').insert({
      'from_id': me,
      'to_id': toId,
      'call_id': callId,
      'kind': kind,
      'payload': payload,
    });
  } catch (_) {}
}

// ------------------------------------------------------------ SESSION

class CallSession {
  CallSession(
      {required this.peerId,
      required this.peerName,
      required this.video,
      required this.caller,
      required this.callId});

  final String peerId, peerName, callId;
  final bool video, caller;

  rtc.RTCPeerConnection? pc;
  rtc.MediaStream? local;
  final localR = rtc.RTCVideoRenderer();
  final remoteR = rtc.RTCVideoRenderer();

  final state = ValueNotifier<String>('init');
  final muted = ValueNotifier<bool>(false);
  final speaker = ValueNotifier<bool>(false);
  final camOff = ValueNotifier<bool>(false);
  final seconds = ValueNotifier<int>(0);

  Timer? tick, ringTimeout;
  bool ended = false, remoteSet = false, renderersOn = false;
  final pending = <rtc.RTCIceCandidate>[];
  DateTime? connectedAt;
  String endReason = '';
  String outcome = 'done';

  Future<void> prepare() async {
    await localR.initialize();
    await remoteR.initialize();
    renderersOn = true;
    local = await rtc.navigator.mediaDevices.getUserMedia({
      'audio': true,
      'video': video ? {'facingMode': 'user'} : false,
    });
    localR.srcObject = local;
    final p = await rtc.createPeerConnection(iceConfig());
    pc = p;
    for (final t in local!.getTracks()) {
      await p.addTrack(t, local!);
    }
    p.onIceCandidate = (c) {
      final cand = c.candidate;
      if (cand != null && cand.isNotEmpty) {
        sendSignal(peerId, callId, 'ice', {
          'candidate': cand,
          'sdpMid': c.sdpMid,
          'sdpMLineIndex': c.sdpMLineIndex,
        });
      }
    };
    p.onTrack = (e) {
      if (e.streams.isNotEmpty) remoteR.srcObject = e.streams[0];
    };
    p.onConnectionState = (s) {
      if (s == rtc.RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _connected();
      } else if (s ==
          rtc.RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        _end('Connection fail ho gaya', out: 'failed');
      }
    };
    speaker.value = video;
    try {
      await rtc.Helper.setSpeakerphoneOn(video);
    } catch (_) {}
  }

  Future<void> startCaller() async {
    state.value = 'calling';
    try {
      final offer = await pc!.createOffer();
      await pc!.setLocalDescription(offer);
      await sendSignal(peerId, callId, 'offer',
          {'sdp': offer.sdp, 'type': offer.type, 'video': video});
      ringTimeout = Timer(const Duration(seconds: 45), () {
        _end('Jawab nahi aaya', out: 'missed');
      });
    } catch (e) {
      _end('Call shuru nahi hui', out: 'failed', notify: false);
    }
  }

  Future<void> startCallee(Map<String, dynamic> offer) async {
    state.value = 'connecting';
    try {
      await pc!.setRemoteDescription(rtc.RTCSessionDescription(
          offer['sdp'] as String?, offer['type'] as String?));
      remoteSet = true;
      await _flush();
      final ans = await pc!.createAnswer();
      await pc!.setLocalDescription(ans);
      await sendSignal(peerId, callId, 'answer',
          {'sdp': ans.sdp, 'type': ans.type});
    } catch (e) {
      _end('Call connect nahi hui', out: 'failed');
    }
  }

  Future<void> _flush() async {
    for (final c in pending) {
      try {
        await pc?.addCandidate(c);
      } catch (_) {}
    }
    pending.clear();
  }

  Future<void> onSignal(String kind, Map<String, dynamic> p) async {
    if (ended) return;
    try {
      switch (kind) {
        case 'answer':
          {
            if (!caller || pc == null) return;
            ringTimeout?.cancel();
            await pc!.setRemoteDescription(rtc.RTCSessionDescription(
                p['sdp'] as String?, p['type'] as String?));
            remoteSet = true;
            await _flush();
            if (state.value != 'connected') state.value = 'connecting';
            break;
          }
        case 'ice':
          {
            final c = rtc.RTCIceCandidate(
                p['candidate'] as String?,
                p['sdpMid'] as String?,
                (p['sdpMLineIndex'] as num?)?.toInt());
            if (remoteSet) {
              await pc?.addCandidate(c);
            } else {
              pending.add(c);
            }
            break;
          }
        case 'end':
          _end('Call khatam', out: connectedAt != null ? 'done' : 'missed', notify: false);
          break;
        case 'reject':
          _end('Call decline hui', out: 'declined', notify: false);
          break;
        case 'busy':
          _end('User busy hai', out: 'busy', notify: false);
          break;
      }
    } catch (_) {}
  }

  void _connected() {
    if (ended || state.value == 'connected') return;
    ringTimeout?.cancel();
    connectedAt = DateTime.now();
    state.value = 'connected';
    tick = Timer.periodic(const Duration(seconds: 1), (_) => seconds.value++);
  }

  void toggleMute() {
    muted.value = !muted.value;
    for (final t in (local?.getAudioTracks() ?? <rtc.MediaStreamTrack>[])) {
      t.enabled = !muted.value;
    }
  }

  Future<void> toggleSpeaker() async {
    speaker.value = !speaker.value;
    try {
      await rtc.Helper.setSpeakerphoneOn(speaker.value);
    } catch (_) {}
  }

  void toggleCam() {
    camOff.value = !camOff.value;
    for (final t in (local?.getVideoTracks() ?? <rtc.MediaStreamTrack>[])) {
      t.enabled = !camOff.value;
    }
  }

  Future<void> switchCam() async {
    final v = local?.getVideoTracks() ?? <rtc.MediaStreamTrack>[];
    if (v.isNotEmpty) {
      try {
        await rtc.Helper.switchCamera(v.first);
      } catch (_) {}
    }
  }

  void hangUp() {
    _end('Aapne call khatam ki',
        out: connectedAt != null ? 'done' : (caller ? 'cancelled' : 'declined'));
  }

  Future<void> _end(String reason,
      {required String out, bool notify = true}) async {
    if (ended) return;
    ended = true;
    endReason = reason;
    outcome = out;
    tick?.cancel();
    ringTimeout?.cancel();
    if (notify) await sendSignal(peerId, callId, 'end', {});
    state.value = 'ended';
    CallHub.instance.finish(this);
    if (caller) _logCall();
    await releaseMedia();
  }

  Future<void> releaseMedia() async {
    try {
      for (final t in (local?.getTracks() ?? <rtc.MediaStreamTrack>[])) {
        await t.stop();
      }
      await local?.dispose();
      local = null;
      await pc?.close();
      pc = null;
    } catch (_) {}
  }

  Future<void> disposeRenderers() async {
    if (!renderersOn) return;
    renderersOn = false;
    try {
      localR.srcObject = null;
      remoteR.srcObject = null;
      await localR.dispose();
      await remoteR.dispose();
    } catch (_) {}
  }

  Future<void> _logCall() async {
    final kind = video ? 'video' : 'voice';
    String? text;
    if (connectedAt != null) {
      text = '${video ? '📹' : '📞'} ${video ? 'Video' : 'Voice'} call • ${fmtDur(seconds.value)}';
    } else if (outcome == 'declined') {
      text = 'Call declined ($kind)';
    } else if (outcome == 'missed' || outcome == 'cancelled' || outcome == 'busy') {
      text = 'Missed $kind call';
    }
    if (text == null) return;
    try {
      await sb.from('messages').insert({
        'sender_id': me,
        'receiver_id': peerId,
        'content': text,
        'type': 'text',
      });
    } catch (_) {}
  }
}

// ------------------------------------------------------------ HUB

class CallHub {
  CallHub._();
  static final CallHub instance = CallHub._();

  StreamSubscription<List<Map<String, dynamic>>>? sub;
  CallSession? active;
  String? ringing;
  bool first = true;
  final handled = <int>{};
  final early = <String, List<Map<String, dynamic>>>{};
  final endedCallId = ValueNotifier<String?>(null);

  void start() {
    if (sub != null) return;
    first = true;
    sub = sb
        .from('call_signals')
        .stream(primaryKey: ['id'])
        .eq('to_id', me)
        .listen(_onRows, onError: (_) {});
  }

  void stop() {
    sub?.cancel();
    sub = null;
  }

  void finish(CallSession s) {
    if (active == s) active = null;
  }

  Future<void> _del(int id) async {
    try {
      await sb.from('call_signals').delete().eq('id', id);
    } catch (_) {}
  }

  void _onRows(List<Map<String, dynamic>> rows) {
    final sorted = [...rows]
      ..sort((a, b) => (a['id'] as int).compareTo(b['id'] as int));
    for (final r in sorted) {
      final id = r['id'] as int;
      if (!handled.add(id)) continue;
      _del(id);
      if (first) continue; // purane (stale) signals ignore
      _handle(r);
    }
    first = false;
    if (handled.length > 500) handled.clear();
  }

  Future<String> _nameOf(String id) async {
    try {
      final p = await sb
          .from('profiles')
          .select('name, email')
          .eq('id', id)
          .maybeSingle();
      return (p?['name'] ?? p?['email'] ?? 'Unknown').toString();
    } catch (_) {
      return 'Unknown';
    }
  }

  Future<void> _handle(Map<String, dynamic> r) async {
    final kind = r['kind'] as String;
    final cid = r['call_id'] as String;
    final from = r['from_id'] as String;
    final payload = Map<String, dynamic>.from((r['payload'] as Map?) ?? {});

    if (kind == 'offer') {
      if (active != null || ringing != null) {
        await sendSignal(from, cid, 'busy', {});
        return;
      }
      ringing = cid;
      early[cid] = [];
      final name = await _nameOf(from);
      final nav = navKey.currentState;
      if (nav == null) {
        ringing = null;
        return;
      }
      nav.push(MaterialPageRoute(
          builder: (_) => IncomingCallPage(
              callId: cid,
              peerId: from,
              peerName: name,
              video: payload['video'] == true,
              offer: payload)));
      return;
    }

    final a = active;
    if (a != null && a.callId == cid) {
      a.onSignal(kind, payload);
      return;
    }
    if (ringing == cid) {
      if (kind == 'end') {
        endedCallId.value = cid;
        early.remove(cid);
      } else {
        early[cid]?.add({'kind': kind, 'payload': payload});
      }
    }
  }

  void drainEarly(CallSession s) {
    final list = early.remove(s.callId) ?? [];
    for (final x in list) {
      s.onSignal(x['kind'] as String, x['payload'] as Map<String, dynamic>);
    }
  }
}

// ------------------------------------------------------------ START CALL

Future<void> startCall(BuildContext context, String peerId, String peerName,
    {required bool video}) async {
  final hub = CallHub.instance;
  if (hub.active != null || hub.ringing != null) {
    snack(context, 'Pehle se ek call chal rahi hai');
    return;
  }
  final s = CallSession(
      peerId: peerId,
      peerName: peerName,
      video: video,
      caller: true,
      callId: '${DateTime.now().millisecondsSinceEpoch}_${me.substring(0, 6)}');
  hub.active = s;
  try {
    await s.prepare();
  } catch (e) {
    hub.active = null;
    await s.releaseMedia();
    await s.disposeRenderers();
    if (context.mounted) {
      snack(context, 'Mic/camera ki permission chahiye: $e');
    }
    return;
  }
  if (!context.mounted) {
    s.hangUp();
    return;
  }
  Navigator.push(
      context, MaterialPageRoute(builder: (_) => CallPage(session: s)));
  s.startCaller();
}

// ------------------------------------------------------------ INCOMING

class IncomingCallPage extends StatefulWidget {
  final String callId, peerId, peerName;
  final bool video;
  final Map<String, dynamic> offer;
  const IncomingCallPage(
      {super.key,
      required this.callId,
      required this.peerId,
      required this.peerName,
      required this.video,
      required this.offer});
  @override
  State<IncomingCallPage> createState() => _IncomingCallPageState();
}

class _IncomingCallPageState extends State<IncomingCallPage> {
  Timer? ringTimer, timeout;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _ring();
    ringTimer = Timer.periodic(const Duration(seconds: 2), (_) => _ring());
    timeout = Timer(const Duration(seconds: 40), _decline);
    CallHub.instance.endedCallId.addListener(_onEnded);
  }

  void _ring() {
    HapticFeedback.vibrate();
    SystemSound.play(SystemSoundType.alert);
  }

  void _onEnded() {
    if (CallHub.instance.endedCallId.value == widget.callId && mounted) {
      Navigator.pop(context);
    }
  }

  @override
  void dispose() {
    ringTimer?.cancel();
    timeout?.cancel();
    CallHub.instance.endedCallId.removeListener(_onEnded);
    if (CallHub.instance.ringing == widget.callId) {
      CallHub.instance.ringing = null;
    }
    super.dispose();
  }

  Future<void> _decline() async {
    if (busy) return;
    busy = true;
    await sendSignal(widget.peerId, widget.callId, 'reject', {});
    CallHub.instance.early.remove(widget.callId);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _accept() async {
    if (busy) return;
    busy = true;
    ringTimer?.cancel();
    timeout?.cancel();
    final hub = CallHub.instance;
    final s = CallSession(
        peerId: widget.peerId,
        peerName: widget.peerName,
        video: widget.video,
        caller: false,
        callId: widget.callId);
    hub.active = s;
    try {
      await s.prepare();
    } catch (e) {
      hub.active = null;
      await s.releaseMedia();
      await s.disposeRenderers();
      await sendSignal(widget.peerId, widget.callId, 'reject', {});
      if (mounted) {
        snack(context, 'Mic/camera ki permission chahiye: $e');
        Navigator.pop(context);
      }
      return;
    }
    if (!mounted) {
      s.hangUp();
      return;
    }
    hub.ringing = null;
    hub.drainEarly(s);
    Navigator.pushReplacement(
        context, MaterialPageRoute(builder: (_) => CallPage(session: s)));
    s.startCallee(widget.offer);
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.peerName;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _decline();
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0B3D36),
        body: SafeArea(
          child: Column(children: [
            const Spacer(),
            CircleAvatar(
                radius: 56,
                child: Text(n.isEmpty ? '?' : n[0].toUpperCase(),
                    style: const TextStyle(fontSize: 44))),
            const SizedBox(height: 16),
            Text(n,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(widget.video ? 'Incoming video call' : 'Incoming voice call',
                style: const TextStyle(color: Colors.white70, fontSize: 16)),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.only(bottom: 48),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                _round(Icons.call_end, Colors.red, _decline),
                _round(widget.video ? Icons.videocam : Icons.call, Colors.green,
                    _accept),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

Widget _round(IconData icon, Color bg, VoidCallback onTap, {double size = 68}) {
  return SizedBox(
    width: size,
    height: size,
    child: FloatingActionButton(
      heroTag: null,
      backgroundColor: bg,
      elevation: 0,
      shape: const CircleBorder(),
      onPressed: onTap,
      child: Icon(icon, color: Colors.white, size: size * 0.45),
    ),
  );
}

// ------------------------------------------------------------ CALL PAGE

class CallPage extends StatefulWidget {
  final CallSession session;
  const CallPage({super.key, required this.session});
  @override
  State<CallPage> createState() => _CallPageState();
}

class _CallPageState extends State<CallPage> {
  CallSession get s => widget.session;

  @override
  void initState() {
    super.initState();
    s.state.addListener(_onState);
  }

  void _onState() {
    if (s.state.value == 'ended') {
      Future.delayed(const Duration(milliseconds: 1200), () {
        if (mounted) Navigator.pop(context);
      });
    }
  }

  @override
  void dispose() {
    s.state.removeListener(_onState);
    if (!s.ended) s.hangUp();
    s.disposeRenderers();
    super.dispose();
  }

  String _status() {
    switch (s.state.value) {
      case 'calling':
        return 'Ringing...';
      case 'connecting':
        return 'Connecting...';
      case 'connected':
        return fmtDur(s.seconds.value);
      case 'ended':
        return s.endReason;
      default:
        return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = s.peerName;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) s.hangUp();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: AnimatedBuilder(
            animation: Listenable.merge(
                [s.state, s.seconds, s.muted, s.speaker, s.camOff]),
            builder: (context, _) {
              final live = s.state.value != 'ended' && s.renderersOn;
              return Stack(children: [
                if (s.video && live)
                  Positioned.fill(
                    child: rtc.RTCVideoView(s.remoteR,
                        objectFit: rtc.RTCVideoViewObjectFit
                            .RTCVideoViewObjectFitCover),
                  )
                else
                  Positioned.fill(
                    child: Center(
                      child: CircleAvatar(
                          radius: 64,
                          child: Text(n.isEmpty ? '?' : n[0].toUpperCase(),
                              style: const TextStyle(fontSize: 52))),
                    ),
                  ),
                Positioned(
                  top: 16,
                  left: 0,
                  right: 0,
                  child: Column(children: [
                    Text(n,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Text(_status(),
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 16)),
                  ]),
                ),
                if (s.video && live && !s.camOff.value)
                  Positioned(
                    right: 12,
                    top: 90,
                    width: 100,
                    height: 140,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: rtc.RTCVideoView(s.localR,
                          mirror: true,
                          objectFit: rtc.RTCVideoViewObjectFit
                              .RTCVideoViewObjectFitCover),
                    ),
                  ),
                Positioned(
                  bottom: 32,
                  left: 0,
                  right: 0,
                  child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                    _round(s.muted.value ? Icons.mic_off : Icons.mic,
                        s.muted.value ? Colors.white30 : Colors.white12,
                        s.toggleMute,
                        size: 56),
                    _round(s.speaker.value ? Icons.volume_up : Icons.hearing,
                        s.speaker.value ? Colors.white30 : Colors.white12,
                        s.toggleSpeaker,
                        size: 56),
                    if (s.video)
                      _round(
                          s.camOff.value ? Icons.videocam_off : Icons.videocam,
                          s.camOff.value ? Colors.white30 : Colors.white12,
                          s.toggleCam,
                          size: 56),
                    if (s.video)
                      _round(Icons.cameraswitch, Colors.white12, s.switchCam,
                          size: 56),
                    _round(Icons.call_end, Colors.red, s.hangUp),
                  ]),
                ),
              ]);
            },
          ),
        ),
      ),
    );
  }
}
