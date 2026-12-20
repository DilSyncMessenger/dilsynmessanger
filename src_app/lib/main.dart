import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart' as fp;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart' as rec;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'business.dart';
import 'call.dart';
import 'common.dart';
import 'config.dart';
import 'groups.dart';
import 'status.dart';
import 'widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
  runApp(const DilSyn());
}

class DilSyn extends StatelessWidget {
  const DilSyn({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'DilSyn Messenger',
        navigatorKey: navKey,
        debugShowCheckedModeBanner: false,
        theme: ThemeData(colorSchemeSeed: teal, useMaterial3: true),
        home: StreamBuilder<AuthState>(
          stream: sb.auth.onAuthStateChange,
          builder: (c, s) => sb.auth.currentSession == null
              ? const LoginPage()
              : const HomePage(),
        ),
      );
}

// ---------------------------------------------------------------- LOGIN

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final name = TextEditingController();
  final email = TextEditingController();
  final pass = TextEditingController();
  bool signup = false, busy = false;

  void _msg(String m) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
    }
  }

  Future<void> submit() async {
    setState(() => busy = true);
    try {
      if (signup) {
        await sb.auth.signUp(
            email: email.text.trim(),
            password: pass.text,
            data: {'name': name.text.trim()});
      } else {
        await sb.auth.signInWithPassword(
            email: email.text.trim(), password: pass.text);
      }
    } on AuthException catch (e) {
      _msg(e.message);
    } catch (e) {
      _msg('$e');
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(children: [
            const Icon(Icons.chat_bubble, size: 72, color: teal),
            const SizedBox(height: 8),
            const Text('DilSyn Messenger',
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
            const SizedBox(height: 24),
            if (signup)
              TextField(
                  controller: name,
                  decoration: const InputDecoration(
                      labelText: 'Naam', border: OutlineInputBorder())),
            if (signup) const SizedBox(height: 12),
            TextField(
                controller: email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                    labelText: 'Email', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            TextField(
                controller: pass,
                obscureText: true,
                decoration: const InputDecoration(
                    labelText: 'Password', border: OutlineInputBorder())),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: busy ? null : submit,
                child: Text(signup ? 'Account banayein' : 'Login'),
              ),
            ),
            TextButton(
              onPressed: () => setState(() => signup = !signup),
              child: Text(signup
                  ? 'Pehle se account hai? Login'
                  : 'Naya account banayein'),
            ),
          ]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- HOME

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<Map<String, dynamic>> users = [];
  List<Map<String, dynamic>> msgs = [];
  String? error;
  bool marking = false;
  final search = TextEditingController();
  Timer? beat;
  StreamSubscription<List<Map<String, dynamic>>>? sub;
  Map<String, String> labels = {};
  String filter = 'All';

  @override
  void initState() {
    super.initState();
    _loadUsers();
    _loadLabels();
    _touch();
    CallHub.instance.start();
    beat = Timer.periodic(const Duration(seconds: 30), (_) {
      _touch();
      _loadUsers();
      _loadLabels();
    });
    sub = sb
        .from('messages')
        .stream(primaryKey: ['id'])
        .order('created_at', ascending: false)
        .listen((data) {
      if (!mounted) return;
      setState(() => msgs = data);
      if (data.any((m) => m['receiver_id'] == me && m['delivered_at'] == null)) {
        _markDelivered();
      }
    }, onError: (e) {
      if (mounted) setState(() => error = '$e');
    });
  }

  @override
  void dispose() {
    beat?.cancel();
    sub?.cancel();
    CallHub.instance.stop();
    search.dispose();
    super.dispose();
  }

  Future<void> _touch() async {
    try {
      await sb.from('profiles').update({'last_seen': nowIso()}).eq('id', me);
    } catch (_) {}
  }

  Future<void> _markDelivered() async {
    if (marking) return;
    marking = true;
    try {
      await sb
          .from('messages')
          .update({'delivered_at': nowIso()})
          .eq('receiver_id', me)
          .isFilter('delivered_at', null);
    } catch (_) {}
    marking = false;
  }

  Future<void> _loadLabels() async {
    try {
      final r = await sb.from('chat_labels').select().eq('owner_id', me);
      if (mounted) {
        setState(() => labels = {
              for (final x in r) x['peer_id'] as String: x['label'] as String
            });
      }
    } catch (_) {}
  }

  void _go(Widget page) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }

  Future<void> _loadUsers() async {
    try {
      final r = await sb
          .from('profiles')
          .select()
          .neq('id', me)
          .order('name');
      if (mounted) setState(() => users = List<Map<String, dynamic>>.from(r));
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  String _name(Map<String, dynamic> u) =>
      (u['name'] ?? u['email'] ?? '?').toString();

  @override
  Widget build(BuildContext context) {
    final q = search.text.trim().toLowerCase();
    final last = <String, Map<String, dynamic>>{};
    final unread = <String, int>{};
    for (final m in msgs) {
      final peer =
          (m['sender_id'] == me ? m['receiver_id'] : m['sender_id']) as String;
      last.putIfAbsent(peer, () => m);
      if (m['receiver_id'] == me &&
          m['read_at'] == null &&
          m['deleted'] != true) {
        unread[peer] = (unread[peer] ?? 0) + 1;
      }
    }
    final list = users
        .where((u) =>
            (filter == 'All' || labels[u['id']] == filter) &&
            (q.isEmpty ||
                _name(u).toLowerCase().contains(q) ||
                (u['email'] ?? '').toString().toLowerCase().contains(q)))
        .toList();
    list.sort((a, b) {
      final la = last[a['id']];
      final lb = last[b['id']];
      if (la != null && lb != null) {
        return lb['created_at'].toString().compareTo(la['created_at'].toString());
      }
      if (la != null) return -1;
      if (lb != null) return 1;
      return _name(a).compareTo(_name(b));
    });

    return DefaultTabController(
      length: 3,
      child: Scaffold(
      appBar: AppBar(
        title: const Text('DilSyn Messenger'),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) {
              switch (v) {
                case 'biz':
                  _go(const BusinessPage());
                  break;
                case 'catalog':
                  _go(CatalogPage(ownerId: me, ownerName: 'Mera'));
                  break;
                case 'quick':
                  _go(const QuickRepliesPage());
                  break;
                case 'broadcast':
                  _go(const BroadcastPage());
                  break;
                case 'logout':
                  sb.auth.signOut();
                  break;
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'biz', child: Text('My Business')),
              PopupMenuItem(value: 'catalog', child: Text('My Catalog')),
              PopupMenuItem(value: 'quick', child: Text('Quick replies')),
              PopupMenuItem(value: 'broadcast', child: Text('Broadcast')),
              PopupMenuItem(value: 'logout', child: Text('Logout')),
            ],
          ),
        ],
        bottom: const TabBar(tabs: [
          Tab(text: 'Chats'),
          Tab(text: 'Groups'),
          Tab(text: 'Status'),
        ]),
      ),
      body: TabBarView(children: [
        Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: TextField(
            controller: search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Search',
              prefixIcon: const Icon(Icons.search),
              filled: true,
              contentPadding: EdgeInsets.zero,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide.none),
            ),
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            children: [
              for (final l in ['All', ...labelNames])
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ChoiceChip(
                    label: Text(l),
                    selected: filter == l,
                    onSelected: (_) => setState(() => filter = l),
                  ),
                ),
            ],
          ),
        ),
        if (error != null)
          Padding(
              padding: const EdgeInsets.all(8),
              child: Text('Error: $error',
                  style: const TextStyle(color: Colors.red))),
        Expanded(
          child: list.isEmpty
              ? const Center(child: Text('Koi user nahi mila'))
              : ListView.separated(
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (c, i) {
                    final u = list[i];
                    final n = _name(u);
                    final lm = last[u['id']];
                    final un = unread[u['id']] ?? 0;
                    final online = lastSeenText(u['last_seen']?.toString()) ==
                        'online';
                    return ListTile(
                      leading: Stack(children: [
                        CircleAvatar(
                            child: Text(n.isEmpty ? '?' : n[0].toUpperCase())),
                        if (online)
                          Positioned(
                            right: 0,
                            bottom: 0,
                            child: Container(
                              width: 12,
                              height: 12,
                              decoration: BoxDecoration(
                                  color: Colors.green,
                                  shape: BoxShape.circle,
                                  border:
                                      Border.all(color: Colors.white, width: 2)),
                            ),
                          ),
                      ]),
                      title: Row(children: [
                        Flexible(
                            child: Text(n, overflow: TextOverflow.ellipsis)),
                        if (u['is_business'] == true)
                          const Padding(
                              padding: EdgeInsets.only(left: 4),
                              child: Icon(Icons.storefront,
                                  size: 16, color: teal)),
                        if (labels[u['id']] != null)
                          Container(
                            margin: const EdgeInsets.only(left: 6),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(
                                color: labelColor(labels[u['id']]!),
                                borderRadius: BorderRadius.circular(8)),
                            child: Text(labels[u['id']]!,
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 10)),
                          ),
                      ]),
                      subtitle: lm == null
                          ? Text((u['email'] ?? '').toString())
                          : Row(children: [
                              if (lm['sender_id'] == me && lm['deleted'] != true)
                                Padding(
                                    padding: const EdgeInsets.only(right: 3),
                                    child: Ticks(lm)),
                              Expanded(
                                  child: Text(preview(lm),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis)),
                            ]),
                      trailing: lm == null
                          ? null
                          : Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(hhmm(lm['created_at'].toString()),
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: un > 0 ? teal : Colors.grey)),
                                if (un > 0)
                                  Container(
                                    margin: const EdgeInsets.only(top: 4),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 7, vertical: 2),
                                    decoration: BoxDecoration(
                                        color: teal,
                                        borderRadius: BorderRadius.circular(10)),
                                    child: Text('$un',
                                        style: const TextStyle(
                                            color: Colors.white, fontSize: 12)),
                                  ),
                              ],
                            ),
                      onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => ChatPage(
                                  peerId: u['id'] as String,
                                  peerName: n))).then((_) => _loadLabels()),
                    );
                  },
                ),
        ),
      ]),
        const GroupsTab(),
        const StatusTab(),
      ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- CHAT

class ChatPage extends StatefulWidget {
  final String peerId, peerName;
  const ChatPage({super.key, required this.peerId, required this.peerName});
  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final ctrl = TextEditingController();
  final searchCtrl = TextEditingController();
  final recorder = rec.AudioRecorder();
  bool searching = false, recording = false, readBusy = false, uploading = false;
  int recSecs = 0;
  Timer? recTimer, tick;
  String? peerSeen;
  Map<String, dynamic>? replyTo;
  StreamSubscription? peerSub;
  String? label;
  List<Map<String, dynamic>> quick = [];

  late final Stream<List<Map<String, dynamic>>> stream = sb
      .from('messages')
      .stream(primaryKey: ['id']).order('created_at', ascending: false);

  @override
  void initState() {
    super.initState();
    _loadExtras();
    peerSub = sb
        .from('profiles')
        .stream(primaryKey: ['id'])
        .eq('id', widget.peerId)
        .listen((rows) {
      if (!mounted || rows.isEmpty) return;
      setState(() => peerSeen = rows.first['last_seen']?.toString());
    }, onError: (_) {});
    tick = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    peerSub?.cancel();
    tick?.cancel();
    recTimer?.cancel();
    recorder.dispose();
    ctrl.dispose();
    searchCtrl.dispose();
    super.dispose();
  }

  void _snack(String m) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
    }
  }

  Future<void> _loadExtras() async {
    try {
      final q = await sb
          .from('quick_replies')
          .select()
          .eq('owner_id', me)
          .order('shortcut');
      final l = await sb
          .from('chat_labels')
          .select()
          .eq('owner_id', me)
          .eq('peer_id', widget.peerId);
      if (!mounted) return;
      setState(() {
        quick = List<Map<String, dynamic>>.from(q);
        label = l.isEmpty ? null : l.first['label'] as String;
      });
    } catch (_) {}
  }

  Future<void> _setLabel(String? l) async {
    try {
      if (l == null) {
        await sb
            .from('chat_labels')
            .delete()
            .eq('owner_id', me)
            .eq('peer_id', widget.peerId);
      } else {
        await sb.from('chat_labels').upsert(
            {'owner_id': me, 'peer_id': widget.peerId, 'label': l},
            onConflict: 'owner_id,peer_id');
      }
      if (mounted) setState(() => label = l);
    } catch (e) {
      _snack('Label nahi laga: $e');
    }
  }

  void _labelSheet() {
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final l in labelNames)
            ListTile(
              leading: Icon(Icons.label, color: labelColor(l)),
              title: Text(l),
              trailing: label == l ? const Icon(Icons.check) : null,
              onTap: () {
                Navigator.pop(context);
                _setLabel(l);
              },
            ),
          if (label != null)
            ListTile(
              leading: const Icon(Icons.label_off),
              title: const Text('Label hatayein'),
              onTap: () {
                Navigator.pop(context);
                _setLabel(null);
              },
            ),
        ]),
      ),
    );
  }

  Future<void> _sendProduct() async {
    final p = await Navigator.push<Map<String, dynamic>>(
        context,
        MaterialPageRoute(
            builder: (_) =>
                CatalogPage(ownerId: me, ownerName: 'Mera', pick: true)));
    if (p == null) return;
    final text = [p['name'], p['price'], p['description']]
        .where((e) => e != null && e.toString().trim().isNotEmpty)
        .map((e) => e.toString().trim())
        .join('\n');
    final img = (p['image_url'] ?? '').toString();
    if (img.isNotEmpty) {
      await _insert({
        'type': 'image',
        'media_url': img,
        'file_name': p['name'].toString(),
        'content': text,
      });
    } else {
      await _insert({'content': text});
    }
  }

  Widget _quickBar() {
    final t = ctrl.text;
    if (!t.startsWith('/')) return const SizedBox.shrink();
    final k = t.substring(1).toLowerCase();
    final list =
        quick.where((r) => r['shortcut'].toString().startsWith(k)).toList();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: list.isEmpty
          ? const Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                  'Koi quick reply nahi (menu > Quick replies mein banayein)',
                  style: TextStyle(fontSize: 12, color: Colors.grey)))
          : Wrap(spacing: 6, children: [
              for (final r in list)
                ActionChip(
                  label: Text('/${r['shortcut']}'),
                  onPressed: () {
                    ctrl.text = r['message'].toString();
                    ctrl.selection =
                        TextSelection.collapsed(offset: ctrl.text.length);
                    setState(() {});
                  },
                ),
            ]),
    );
  }

  Future<void> _markRead() async {
    if (readBusy) return;
    readBusy = true;
    try {
      final now = nowIso();
      await sb
          .from('messages')
          .update({'read_at': now, 'delivered_at': now})
          .eq('sender_id', widget.peerId)
          .eq('receiver_id', me)
          .isFilter('read_at', null);
    } catch (_) {}
    readBusy = false;
  }

  Future<void> _insert(Map<String, dynamic> extra) async {
    final row = <String, dynamic>{
      'sender_id': me,
      'receiver_id': widget.peerId,
      'content': '',
      'type': 'text',
      ...extra,
    };
    if (replyTo != null) row['reply_to'] = replyTo!['id'];
    setState(() => replyTo = null);
    try {
      await sb.from('messages').insert(row);
    } catch (e) {
      _snack('Send nahi hua: $e');
    }
  }

  Future<void> _sendText() async {
    final t = ctrl.text.trim();
    if (t.isEmpty) return;
    ctrl.clear();
    setState(() {});
    await _insert({'content': t});
  }

  Future<String> _upload(Uint8List bytes, String name) => uploadMedia(bytes, name);

  Future<void> _attach(fp.FileType type) async {
    try {
      final files = await fp.FilePicker.pickFiles(type: type);
      if (files.isEmpty) return;
      final f = files.first;
      final bytes = await f.readAsBytes();
      if (bytes.length > 25 * 1024 * 1024) {
        _snack('File 25 MB se choti honi chahiye');
        return;
      }
      setState(() => uploading = true);
      final url = await _upload(bytes, f.name);
      await _insert({
        'type': type == fp.FileType.image ? 'image' : 'file',
        'media_url': url,
        'file_name': f.name,
      });
    } catch (e) {
      _snack('Upload nahi hua: $e');
    }
    if (mounted) setState(() => uploading = false);
  }

  void _attachMenu() {
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.photo, color: teal),
            title: const Text('Photo'),
            onTap: () {
              Navigator.pop(context);
              _attach(fp.FileType.image);
            },
          ),
          ListTile(
            leading: const Icon(Icons.insert_drive_file, color: teal),
            title: const Text('File'),
            onTap: () {
              Navigator.pop(context);
              _attach(fp.FileType.any);
            },
          ),
          ListTile(
            leading: const Icon(Icons.inventory_2, color: teal),
            title: const Text('Product (apne catalog se)'),
            onTap: () {
              Navigator.pop(context);
              _sendProduct();
            },
          ),
        ]),
      ),
    );
  }

  Future<void> _startRec() async {
    try {
      if (!await recorder.hasPermission()) {
        _snack('Microphone ki permission chahiye');
        return;
      }
      final dir = await getTemporaryDirectory();
      final path =
          '${dir.path}/vn_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await recorder.start(const rec.RecordConfig(), path: path);
      setState(() {
        recording = true;
        recSecs = 0;
      });
      recTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => recSecs++);
      });
    } catch (e) {
      _snack('Recording shuru nahi hui: $e');
    }
  }

  Future<void> _stopRec({required bool send}) async {
    recTimer?.cancel();
    String? p;
    try {
      p = await recorder.stop();
    } catch (_) {}
    if (mounted) setState(() => recording = false);
    if (p == null) return;
    try {
      if (!send || recSecs < 1) {
        await File(p).delete();
        return;
      }
      setState(() => uploading = true);
      final bytes = await File(p).readAsBytes();
      final url = await _upload(bytes, 'voice.m4a');
      await _insert({'type': 'audio', 'media_url': url, 'file_name': 'voice.m4a'});
      await File(p).delete();
    } catch (e) {
      _snack('Voice note nahi gaya: $e');
    }
    if (mounted) setState(() => uploading = false);
  }

  Future<void> _delete(Map<String, dynamic> m) async {
    try {
      await sb.from('messages').update({
        'deleted': true,
        'content': '',
        'media_url': null,
        'file_name': null,
      }).eq('id', m['id']);
    } catch (e) {
      _snack('Delete nahi hua: $e');
    }
  }

  void _menu(Map<String, dynamic> m) {
    if (m['deleted'] == true) return;
    final mine = m['sender_id'] == me;
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.reply),
            title: const Text('Reply'),
            onTap: () {
              Navigator.pop(context);
              setState(() => replyTo = m);
            },
          ),
          if (m['type'] == 'text')
            ListTile(
              leading: const Icon(Icons.copy),
              title: const Text('Copy'),
              onTap: () {
                Navigator.pop(context);
                Clipboard.setData(ClipboardData(text: m['content'].toString()));
              },
            ),
          if (mine)
            ListTile(
              leading: const Icon(Icons.delete, color: Colors.red),
              title: const Text('Delete for everyone'),
              onTap: () {
                Navigator.pop(context);
                _delete(m);
              },
            ),
        ]),
      ),
    );
  }

  Widget _content(Map<String, dynamic> m) {
    if (m['deleted'] == true) {
      return const Text('🚫 This message was deleted',
          style: TextStyle(fontStyle: FontStyle.italic, color: Colors.black54));
    }
    final url = (m['media_url'] ?? '').toString();
    switch (m['type']) {
      case 'image':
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
        return Text(m['content'].toString(),
            style: const TextStyle(fontSize: 16, color: Colors.black87));
    }
  }

  Widget _bubble(Map<String, dynamic> m, Map<dynamic, Map<String, dynamic>> byId) {
    final mine = m['sender_id'] == me;
    final deleted = m['deleted'] == true;
    Widget? quote;
    if (m['reply_to'] != null && !deleted) {
      final r = byId[m['reply_to']];
      quote = Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
            color: Colors.black12,
            borderRadius: BorderRadius.circular(6),
            border: const Border(left: BorderSide(color: teal, width: 3))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(r == null ? 'Message' : (r['sender_id'] == me ? 'You' : widget.peerName),
              style: const TextStyle(
                  fontSize: 12, fontWeight: FontWeight.bold, color: teal)),
          Text(r == null ? '' : preview(r),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: Colors.black87)),
        ]),
      );
    }
    return GestureDetector(
      onLongPress: () => _menu(m),
      child: Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 3),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.78),
          decoration: BoxDecoration(
            color: mine ? const Color(0xFFDCF8C6) : Colors.grey.shade200,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (m['is_auto'] == true)
                const Text('Automatic reply',
                    style: TextStyle(
                        fontSize: 10,
                        fontStyle: FontStyle.italic,
                        color: Colors.black54)),
              if (quote != null) quote,
              _content(m),
              Align(
                alignment: Alignment.bottomRight,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(hhmm(m['created_at'].toString()),
                      style: const TextStyle(fontSize: 10, color: Colors.black54)),
                  if (mine && !deleted) ...[
                    const SizedBox(width: 3),
                    Ticks(m),
                  ],
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _inputBar() {
    if (recording) {
      final mm = (recSecs ~/ 60).toString().padLeft(2, '0');
      final ss = (recSecs % 60).toString().padLeft(2, '0');
      return Padding(
        padding: const EdgeInsets.all(8),
        child: Row(children: [
          IconButton(
              icon: const Icon(Icons.delete, color: Colors.red),
              onPressed: () => _stopRec(send: false)),
          const Icon(Icons.fiber_manual_record, color: Colors.red, size: 14),
          const SizedBox(width: 6),
          Text('Recording  $mm:$ss'),
          const Spacer(),
          CircleAvatar(
            backgroundColor: teal,
            child: IconButton(
                icon: const Icon(Icons.send, color: Colors.white),
                onPressed: () => _stopRec(send: true)),
          ),
        ]),
      );
    }
    final hasText = ctrl.text.trim().isNotEmpty;
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Row(children: [
        IconButton(
            icon: const Icon(Icons.attach_file),
            onPressed: uploading ? null : _attachMenu),
        Expanded(
          child: TextField(
            controller: ctrl,
            minLines: 1,
            maxLines: 4,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Message likhein',
              filled: true,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide.none),
            ),
          ),
        ),
        const SizedBox(width: 6),
        CircleAvatar(
          backgroundColor: teal,
          child: IconButton(
            icon: Icon(hasText ? Icons.send : Icons.mic, color: Colors.white),
            onPressed: uploading ? null : (hasText ? _sendText : _startRec),
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: searching
            ? TextField(
                controller: searchCtrl,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                    hintText: 'Chat mein search', border: InputBorder.none),
              )
            : InkWell(
                onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => PeerInfoPage(
                            peerId: widget.peerId, peerName: widget.peerName))),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.peerName,
                          style: const TextStyle(fontSize: 18)),
                      Text(lastSeenText(peerSeen),
                          style: const TextStyle(fontSize: 12)),
                    ]),
              ),
        actions: [
          IconButton(
            icon: const Icon(Icons.call),
            tooltip: 'Voice call',
            onPressed: () => startCall(context, widget.peerId, widget.peerName,
                video: false),
          ),
          IconButton(
            icon: const Icon(Icons.videocam),
            tooltip: 'Video call',
            onPressed: () => startCall(context, widget.peerId, widget.peerName,
                video: true),
          ),
          IconButton(
            icon: Icon(Icons.label,
                color: label == null ? null : labelColor(label!)),
            tooltip: 'Label',
            onPressed: _labelSheet,
          ),
          IconButton(
            icon: Icon(searching ? Icons.close : Icons.search),
            onPressed: () => setState(() {
              searching = !searching;
              searchCtrl.clear();
            }),
          ),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: StreamBuilder<List<Map<String, dynamic>>>(
            stream: stream,
            builder: (c, s) {
              if (s.hasError) return Center(child: Text('Error: ${s.error}'));
              if (!s.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final all = s.data!;
              final byId = <dynamic, Map<String, dynamic>>{
                for (final m in all) m['id']: m
              };
              var msgs = all
                  .where((m) =>
                      (m['sender_id'] == me && m['receiver_id'] == widget.peerId) ||
                      (m['sender_id'] == widget.peerId && m['receiver_id'] == me))
                  .toList();
              if (msgs.any((m) =>
                  m['sender_id'] == widget.peerId && m['read_at'] == null)) {
                WidgetsBinding.instance
                    .addPostFrameCallback((_) => _markRead());
              }
              final q = searchCtrl.text.trim().toLowerCase();
              if (searching && q.isNotEmpty) {
                msgs = msgs
                    .where((m) =>
                        m['deleted'] != true &&
                        '${m['content']} ${m['file_name'] ?? ''}'
                            .toLowerCase()
                            .contains(q))
                    .toList();
              }
              if (msgs.isEmpty) {
                return Center(
                    child: Text(searching && q.isNotEmpty
                        ? 'Kuch nahi mila'
                        : 'Pehla message bhejein'));
              }
              return ListView.builder(
                reverse: true,
                padding: const EdgeInsets.all(8),
                itemCount: msgs.length,
                itemBuilder: (c, i) => _bubble(msgs[i], byId),
              );
            },
          ),
        ),
        if (uploading) const LinearProgressIndicator(),
        if (replyTo != null)
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 8),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
                color: Colors.grey.shade200,
                borderRadius: BorderRadius.circular(8),
                border: const Border(left: BorderSide(color: teal, width: 4))),
            child: Row(children: [
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(replyTo!['sender_id'] == me ? 'You' : widget.peerName,
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, color: teal)),
                      Text(preview(replyTo!),
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                    ]),
              ),
              IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => replyTo = null)),
            ]),
          ),
        _quickBar(),
        SafeArea(child: _inputBar()),
      ]),
    );
  }
}
