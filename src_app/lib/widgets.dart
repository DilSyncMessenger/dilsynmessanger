import 'dart:async';

import 'package:audioplayers/audioplayers.dart' as ap;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'common.dart';

// ---------------------------------------------------------------- TICKS

class Ticks extends StatelessWidget {
  final Map<String, dynamic> m;
  const Ticks(this.m, {super.key});
  @override
  Widget build(BuildContext context) {
    if (m['read_at'] != null) {
      return const Icon(Icons.done_all, size: 15, color: Colors.blue);
    }
    if (m['delivered_at'] != null) {
      return const Icon(Icons.done_all, size: 15, color: Colors.grey);
    }
    return const Icon(Icons.done, size: 15, color: Colors.grey);
  }
}

// ---------------------------------------------------------------- VOICE

class VoiceBubble extends StatefulWidget {
  final String url;
  const VoiceBubble(this.url, {super.key});
  @override
  State<VoiceBubble> createState() => _VoiceBubbleState();
}

class _VoiceBubbleState extends State<VoiceBubble> {
  final player = ap.AudioPlayer();
  bool playing = false;
  StreamSubscription? s1;

  @override
  void initState() {
    super.initState();
    s1 = player.onPlayerStateChanged.listen((s) {
      if (mounted) setState(() => playing = s == ap.PlayerState.playing);
    });
  }

  @override
  void dispose() {
    s1?.cancel();
    player.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    try {
      if (playing) {
        await player.pause();
      } else if (player.state == ap.PlayerState.paused) {
        await player.resume();
      } else {
        await player.play(ap.UrlSource(widget.url));
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(
        icon: Icon(playing ? Icons.pause_circle : Icons.play_circle,
            size: 36, color: teal),
        onPressed: _toggle,
      ),
      const Text('Voice message', style: TextStyle(color: Colors.black87)),
    ]);
  }
}

class ImageViewer extends StatelessWidget {
  final String url;
  const ImageViewer(this.url, {super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
            backgroundColor: Colors.black, foregroundColor: Colors.white),
        body: Center(child: InteractiveViewer(child: Image.network(url))),
      );
}


/// Chat aur group dono mein message ka content dikhata hai.
Widget messageContent(BuildContext context, Map<String, dynamic> m) {
  if (m['deleted'] == true) {
    return const Text('🚫 This message was deleted',
        style: TextStyle(fontStyle: FontStyle.italic, color: Colors.black54));
  }
  final url = (m['media_url'] ?? '').toString();
  switch (m['type']) {
    case 'image':
      {
        final cap = (m['content'] ?? '').toString();
        return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                onTap: () => Navigator.push(context,
                    MaterialPageRoute(builder: (_) => ImageViewer(url))),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.network(url,
                      width: 220,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) =>
                          const Icon(Icons.broken_image, size: 48)),
                ),
              ),
              if (cap.isNotEmpty)
                Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(cap,
                        style: const TextStyle(
                            fontSize: 15, color: Colors.black87))),
            ]);
      }
    case 'audio':
      return VoiceBubble(url);
    case 'file':
      return InkWell(
        onTap: () =>
            launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.insert_drive_file, color: teal),
          const SizedBox(width: 6),
          Flexible(
              child: Text((m['file_name'] ?? 'File').toString(),
                  style: const TextStyle(
                      color: Colors.black87,
                      decoration: TextDecoration.underline))),
        ]),
      );
    default:
      return Text((m['content'] ?? '').toString(),
          style: const TextStyle(fontSize: 16, color: Colors.black87));
  }
}
