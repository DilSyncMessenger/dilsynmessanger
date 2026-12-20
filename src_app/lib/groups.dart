import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart' as fp;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart' as rec;

import 'business.dart' show deco;
import 'common.dart';
import 'widgets.dart';

Future<Map<String, String>> loadNames() async {
  final p = await sb.from('profiles').select('id, name, email');
  return {
    for (final x in p)
      x['id'] as String: (x['name'] ?? x['email'] ?? '?').toString()
  };
}

// ------------------------------------------------------------ GROUPS TAB

class GroupsTab extends StatefulWidget {
  const GroupsTab({super.key});
  @override
  State<GroupsTab> createState() => _GroupsTabState();
}

class _GroupsTabState extends State<GroupsTab> {
  List<Map<String, dynamic>> groups = [];
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await sb
          .from('group_members')
          .select('group_id, groups(id, name, created_at)')
          .eq('user_id', me);
      final list = <Map<String, dynamic>>[];
      for (final x in r) {
        final g = x['groups'];
        if (g is Map) list.add(Map<String, dynamic>.from(g));
      }
      list.sort((a, b) => a['name']
          .toString()
          .toLowerCase()
          .compareTo(b['name'].toString().toLowerCase()));
      groups = list;
      error = null;
    } catch (e) {
      error = '$e';
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _create() async {
    final ok = await Navigator.push<bool>(context,
        MaterialPageRoute(builder: (_) => const GroupCreatePage()));
    if (ok == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton(
          onPressed: _create, child: const Icon(Icons.group_add)),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(children: [
                if (error != null)
                  Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text('Error: $error',
                          style: const TextStyle(color: Colors.red))),
                if (groups.isEmpty && error == null)
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                        'Abhi koi group nahi. Neeche button se naya group banayein',
                        textAlign: TextAlign.center),
                  ),
                for (final g in groups)
                  ListTile(
                    leading:
                        const CircleAvatar(child: Icon(Icons.group)),
                    title: Text(g['name'].toString()),
                    onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => GroupChatPage(group: g)))
                        .then((_) => _load()),
                  ),
              ]),
            ),
    );
  }
}

// ------------------------------------------------------------ CREATE

class GroupCreatePage extends StatefulWidget {
  const GroupCreatePage({super.key});
  @override
  State<GroupCreatePage> createState() => _GroupCreatePageState();
}

class _GroupCreatePageState extends State<GroupCreatePage> {
  final name = TextEditingController();
  List<Map<String, dynamic>> users = [];
  final selected = <String>{};
  bool loading = true, busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await sb.from('profiles').select().neq('id', me).order('name');
      users = List<Map<String, dynamic>>.from(r);
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _save() async {
    if (name.text.trim().isEmpty || selected.isEmpty) {
      snack(context, 'Group ka naam aur kam az kam 1 member chunein');
      return;
    }
    setState(() => busy = true);
    try {
      await sb.rpc('create_group',
          params: {'p_name': name.text.trim(), 'p_members': selected.toList()});
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) snack(context, 'Group nahi bana: $e');
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Naya group'), actions: [
        TextButton(onPressed: busy ? null : _save, child: const Text('Banayein')),
      ]),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : Column(children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: TextField(
                    controller: name, decoration: deco('Group ka naam')),
              ),
              Expanded(
                child: ListView(children: [
                  for (final u in users)
                    CheckboxListTile(
                      value: selected.contains(u['id']),
                      title: Text((u['name'] ?? u['email'] ?? '?').toString()),
                      subtitle: Text((u['email'] ?? '').toString()),
                      onChanged: (v) => setState(() {
                        if (v == true) {
                          selected.add(u['id'] as String);
                        } else {
                          selected.remove(u['id']);
                        }
                      }),
                    ),
                ]),
              ),
            ]),
    );
  }
}

// ------------------------------------------------------------ GROUP CHAT

class GroupChatPage extends StatefulWidget {
  final Map<String, dynamic> group;
  const GroupChatPage({super.key, required this.group});
  @override
  State<GroupChatPage> createState() => _GroupChatPageState();
}

class _GroupChatPageState extends State<GroupChatPage> {
  final ctrl = TextEditingController();
  final recorder = rec.AudioRecorder();
  bool recording = false, uploading = false;
  int recSecs = 0;
  Timer? recTimer;
  Map<String, String> names = {};

  String get gid => widget.group['id'] as String;

  late final Stream<List<Map<String, dynamic>>> stream = sb
      .from('group_messages')
      .stream(primaryKey: ['id'])
      .eq('group_id', widget.group['id'] as String)
      .order('created_at', ascending: false);

  @override
  void initState() {
    super.initState();
    loadNames().then((n) {
      if (mounted) setState(() => names = n);
    }).catchError((_) {});
  }

  @override
  void dispose() {
    recTimer?.cancel();
    recorder.dispose();
    ctrl.dispose();
    super.dispose();
  }

  void _snack(String m) {
    if (mounted) snack(context, m);
  }

  Future<void> _insert(Map<String, dynamic> extra) async {
    try {
      await sb.from('group_messages').insert({
        'group_id': gid,
        'sender_id': me,
        'content': '',
        'type': 'text',
        ...extra,
      });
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
      final url = await uploadMedia(bytes, f.name);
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
          '${dir.path}/gvn_${DateTime.now().millisecondsSinceEpoch}.m4a';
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
      final url = await uploadMedia(bytes, 'voice.m4a');
      await _insert(
          {'type': 'audio', 'media_url': url, 'file_name': 'voice.m4a'});
      await File(p).delete();
    } catch (e) {
      _snack('Voice note nahi gaya: $e');
    }
    if (mounted) setState(() => uploading = false);
  }

  void _menu(Map<String, dynamic> m) {
    if (m['deleted'] == true) return;
    final mine = m['sender_id'] == me;
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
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
              onTap: () async {
                Navigator.pop(context);
                try {
                  await sb.from('group_messages').update({
                    'deleted': true,
                    'content': '',
                    'media_url': null,
                    'file_name': null,
                  }).eq('id', m['id']);
                } catch (e) {
                  _snack('Delete nahi hua: $e');
                }
              },
            ),
        ]),
      ),
    );
  }

  Widget _bubble(Map<String, dynamic> m) {
    final mine = m['sender_id'] == me;
    final sid = m['sender_id'] as String;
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
              if (!mine)
                Text(names[sid] ?? '...',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors
                            .primaries[sid.hashCode % Colors.primaries.length]
                            .shade700)),
              messageContent(context, m),
              Align(
                alignment: Alignment.bottomRight,
                child: Text(hhmm(m['created_at'].toString()),
                    style:
                        const TextStyle(fontSize: 10, color: Colors.black54)),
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
        title: InkWell(
          onTap: () async {
            final r = await Navigator.push<String>(
                context,
                MaterialPageRoute(
                    builder: (_) => GroupInfoPage(group: widget.group)));
            if (r == 'left' && mounted) Navigator.pop(context);
          },
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.group['name'].toString(),
                style: const TextStyle(fontSize: 18)),
            const Text('Tap karke members dekhein',
                style: TextStyle(fontSize: 12)),
          ]),
        ),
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
              final msgs = s.data!;
              if (msgs.isEmpty) {
                return const Center(child: Text('Pehla message bhejein'));
              }
              return ListView.builder(
                reverse: true,
                padding: const EdgeInsets.all(8),
                itemCount: msgs.length,
                itemBuilder: (c, i) => _bubble(msgs[i]),
              );
            },
          ),
        ),
        if (uploading) const LinearProgressIndicator(),
        SafeArea(child: _inputBar()),
      ]),
    );
  }
}

// ------------------------------------------------------------ GROUP INFO

class GroupInfoPage extends StatefulWidget {
  final Map<String, dynamic> group;
  const GroupInfoPage({super.key, required this.group});
  @override
  State<GroupInfoPage> createState() => _GroupInfoPageState();
}

class _GroupInfoPageState extends State<GroupInfoPage> {
  List<Map<String, dynamic>> members = [];
  Map<String, String> names = {};
  bool loading = true;

  String get gid => widget.group['id'] as String;
  bool get isAdmin =>
      members.any((m) => m['user_id'] == me && m['role'] == 'admin');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await sb
          .from('group_members')
          .select('user_id, role')
          .eq('group_id', gid);
      members = List<Map<String, dynamic>>.from(r);
      names = await loadNames();
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _add() async {
    final have = members.map((m) => m['user_id']).toSet();
    final all = await sb.from('profiles').select('id, name, email').order('name');
    final candidates =
        all.where((u) => !have.contains(u['id'])).toList();
    if (!mounted) return;
    if (candidates.isEmpty) {
      snack(context, 'Add karne ke liye koi aur user nahi');
      return;
    }
    final pick = <String>{};
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Members add karein'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(shrinkWrap: true, children: [
              for (final u in candidates)
                CheckboxListTile(
                  value: pick.contains(u['id']),
                  title: Text((u['name'] ?? u['email'] ?? '?').toString()),
                  onChanged: (v) => set(() {
                    if (v == true) {
                      pick.add(u['id'] as String);
                    } else {
                      pick.remove(u['id']);
                    }
                  }),
                ),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Add')),
          ],
        ),
      ),
    );
    if (ok != true || pick.isEmpty) return;
    try {
      await sb.from('group_members').insert(
          [for (final id in pick) {'group_id': gid, 'user_id': id}]);
    } catch (e) {
      if (mounted) snack(context, 'Add nahi hue: $e');
    }
    _load();
  }

  Future<void> _remove(String userId) async {
    try {
      await sb
          .from('group_members')
          .delete()
          .eq('group_id', gid)
          .eq('user_id', userId);
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
    _load();
  }

  Future<void> _leave() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Group chhodein?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Nahi')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Haan')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await sb
          .from('group_members')
          .delete()
          .eq('group_id', gid)
          .eq('user_id', me);
      if (mounted) Navigator.pop(context, 'left');
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.group['name'].toString())),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text('${members.length} members',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
              if (isAdmin)
                ListTile(
                  leading: const CircleAvatar(
                      backgroundColor: teal,
                      child: Icon(Icons.person_add, color: Colors.white)),
                  title: const Text('Member add karein'),
                  onTap: _add,
                ),
              for (final m in members)
                ListTile(
                  leading: CircleAvatar(
                      child: Text((names[m['user_id']] ?? '?')
                          .substring(0, 1)
                          .toUpperCase())),
                  title: Text(m['user_id'] == me
                      ? 'You'
                      : (names[m['user_id']] ?? '...')),
                  trailing: m['role'] == 'admin'
                      ? const Text('Admin',
                          style: TextStyle(color: teal, fontSize: 12))
                      : (isAdmin && m['user_id'] != me
                          ? IconButton(
                              icon: const Icon(Icons.remove_circle,
                                  color: Colors.red),
                              onPressed: () => _remove(m['user_id'] as String))
                          : null),
                ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.exit_to_app, color: Colors.red),
                title: const Text('Group chhodein',
                    style: TextStyle(color: Colors.red)),
                onTap: _leave,
              ),
            ]),
    );
  }
}
