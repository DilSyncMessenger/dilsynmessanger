import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const teal = Color(0xFF128C7E);
const labelNames = ['New customer', 'Pending', 'Paid', 'Completed', 'VIP'];

Color labelColor(String l) {
  switch (l) {
    case 'New customer':
      return Colors.blue;
    case 'Pending':
      return Colors.orange;
    case 'Paid':
      return Colors.green;
    case 'Completed':
      return Colors.grey;
    default:
      return Colors.purple;
  }
}

final navKey = GlobalKey<NavigatorState>();

SupabaseClient get sb => Supabase.instance.client;
String get me => sb.auth.currentUser!.id;
String nowIso() => DateTime.now().toUtc().toIso8601String();

void snack(BuildContext c, String m) {
  ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));
}

String hhmm(String iso) {
  final d = DateTime.parse(iso).toLocal();
  return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

String lastSeenText(String? iso) {
  if (iso == null) return '';
  final d = DateTime.parse(iso).toLocal();
  final now = DateTime.now();
  if (now.difference(d).inSeconds < 75) return 'online';
  bool same(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
  final t = hhmm(iso);
  if (same(d, now)) return 'last seen today $t';
  if (same(d, now.subtract(const Duration(days: 1)))) {
    return 'last seen yesterday $t';
  }
  return 'last seen ${d.day}/${d.month} $t';
}

String preview(Map<String, dynamic> m) {
  if (m['deleted'] == true) return 'This message was deleted';
  switch (m['type']) {
    case 'image':
      {
        final c = (m['content'] ?? '').toString();
        return c.isEmpty ? '📷 Photo' : '📷 ${c.split('\n').first}';
      }
    case 'audio':
      return '🎤 Voice message';
    case 'file':
      return '📄 ${m['file_name'] ?? 'File'}';
    default:
      return (m['content'] ?? '').toString();
  }
}

String mimeFor(String name) {
  final e = name.toLowerCase().split('.').last;
  switch (e) {
    case 'jpg':
    case 'jpeg':
      return 'image/jpeg';
    case 'png':
      return 'image/png';
    case 'gif':
      return 'image/gif';
    case 'webp':
      return 'image/webp';
    case 'm4a':
      return 'audio/mp4';
    case 'pdf':
      return 'application/pdf';
    default:
      return 'application/octet-stream';
  }
}

Future<String> uploadMedia(Uint8List bytes, String name) async {
  final safe = name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  final path = '$me/${DateTime.now().millisecondsSinceEpoch}_$safe';
  await sb.storage.from('chat-media').uploadBinary(path, bytes,
      fileOptions: FileOptions(contentType: mimeFor(name)));
  return sb.storage.from('chat-media').getPublicUrl(path);
}
