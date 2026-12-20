import 'dart:async';

import 'package:file_picker/file_picker.dart' as fp;
import 'package:flutter/material.dart';

import 'common.dart';
import 'groups.dart' show loadNames;

const statusColors = [
  Color(0xFF128C7E),
  Color(0xFF6A1B9A),
  Color(0xFFC62828),
  Color(0xFF1565C0),
  Color(0xFFEF6C00),
  Color(0xFF37474F),
];

String statusTime(String iso) {
  final d = DateTime.parse(iso).toLocal();
  final now = DateTime.now();
  final same = d.year == now.year && d.month == now.month && d.day == now.day;
  return '${same ? 'Today' : 'Yesterday'} ${hhmm(iso)}';
}

// ------------------------------------------------------------ STATUS TAB

class StatusTab extends StatefulWidget {
  const StatusTab({super.key});
  @override
  State<StatusTab> createState() => _StatusTabState();
}

class _StatusTabState extends State<StatusTab> {
  List<Map<String, dynamic>> all = [];
  Set<int> seen = {};
  Map<String, String> names = {};
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final s = await sb.from('statuses').select().order('created_at');
      final v =
          await sb.from('status_views').select('status_id').eq('viewer_id', me);
      all = List<Map<String, dynamic>>.from(s);
      seen = {for (final x in v) x['status_id'] as int};
      names = await loadNames();
      error = null;
    } catch (e) {
      error = '$e';
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _open(List<Map<String, dynamic>> items, String ownerName,
      {required bool mine}) async {
    var start = mine ? 0 : items.indexWhere((s) => !seen.contains(s['id']));
    if (start < 0) start = 0;
    await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => StatusViewer(
                items: items,
                names: names,
                ownerName: ownerName,
                mine: mine,
                start: start)));
    _load();
  }

  Future<void> _textStatus() async {
    final ok = await Navigator.push<bool>(
        context, MaterialPageRoute(builder: (_) => const TextStatusPage()));
    if (ok == true) _load();
  }

  Future<void> _photoStatus() async {
    try {
      final files = await fp.FilePicker.pickFiles(type: fp.FileType.image);
      if (files.isEmpty) return;
      final f = files.first;
      final bytes = await f.readAsBytes();
      if (!mounted) return;
      final cap = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Caption (optional)'),
          content: TextField(controller: cap),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Post')),
          ],
        ),
      );
      if (ok != true) return;
      final url = await uploadMedia(bytes, f.name);
      await sb.from('statuses').insert({
        'owner_id': me,
        'type': 'image',
        'media_url': url,
        'content': cap.text.trim(),
      });
      _load();
    } catch (e) {
      if (mounted) snack(context, 'Status nahi laga: $e');
    }
  }

  void _addMenu() {
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.text_fields, color: teal),
            title: const Text('Text status'),
            onTap: () {
              Navigator.pop(context);
              _textStatus();
            },
          ),
          ListTile(
            leading: const Icon(Icons.photo, color: teal),
            title: const Text('Photo status'),
            onTap: () {
              Navigator.pop(context);
              _photoStatus();
            },
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final byOwner = <String, List<Map<String, dynamic>>>{};
    for (final s in all) {
      byOwner.putIfAbsent(s['owner_id'] as String, () => []).add(s);
    }
    final mineList = byOwner[me] ?? [];
    final others = byOwner.keys.where((k) => k != me).toList();
    others.sort((a, b) => byOwner[b]!
        .last['created_at']
        .toString()
        .compareTo(byOwner[a]!.last['created_at'].toString()));

    return Scaffold(
      floatingActionButton: FloatingActionButton(
          onPressed: _addMenu, child: const Icon(Icons.add_a_photo)),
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
                ListTile(
                  leading: CircleAvatar(
                    radius: 24,
                    backgroundColor: mineList.isEmpty ? Colors.grey : teal,
                    child: Icon(mineList.isEmpty ? Icons.add : Icons.check,
                        color: Colors.white),
                  ),
                  title: const Text('My status'),
                  subtitle: Text(mineList.isEmpty
                      ? 'Status update lagayein'
                      : '${mineList.length} update • ${statusTime(mineList.last['created_at'].toString())}'),
                  onTap: mineList.isEmpty
                      ? _addMenu
                      : () => _open(mineList, 'My status', mine: true),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Text('Recent updates',
                      style: TextStyle(
                          fontWeight: FontWeight.bold, color: Colors.grey)),
                ),
                if (others.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('Abhi kisi ka status nahi hai',
                        textAlign: TextAlign.center),
                  ),
                for (final k in others)
                  Builder(builder: (context) {
                    final items = byOwner[k]!;
                    final unseen = items.any((s) => !seen.contains(s['id']));
                    final n = names[k] ?? '...';
                    return ListTile(
                      leading: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                                color: unseen ? teal : Colors.grey, width: 2.5)),
                        child: CircleAvatar(
                            child: Text(n.isEmpty ? '?' : n[0].toUpperCase())),
                      ),
                      title: Text(n),
                      subtitle:
                          Text(statusTime(items.last['created_at'].toString())),
                      onTap: () => _open(items, n, mine: false),
                    );
                  }),
              ]),
            ),
    );
  }
}

// ------------------------------------------------------------ VIEWER

class StatusViewer extends StatefulWidget {
  final List<Map<String, dynamic>> items;
  final Map<String, String> names;
  final String ownerName;
  final bool mine;
  final int start;
  const StatusViewer(
      {super.key,
      required this.items,
      required this.names,
      required this.ownerName,
      required this.mine,
      required this.start});
  @override
  State<StatusViewer> createState() => _StatusViewerState();
}

class _StatusViewerState extends State<StatusViewer>
    with SingleTickerProviderStateMixin {
  late final AnimationController ac =
      AnimationController(vsync: this, duration: const Duration(seconds: 5));
  late List<Map<String, dynamic>> items = List.of(widget.items);
  late int i = widget.start;
  List<String> viewers = [];

  @override
  void initState() {
    super.initState();
    ac.addStatusListener((s) {
      if (s == AnimationStatus.completed) _next();
    });
    _show();
  }

  @override
  void dispose() {
    ac.dispose();
    super.dispose();
  }

  void _show() {
    ac.forward(from: 0);
    if (widget.mine) {
      _loadViews();
    } else {
      _markSeen();
    }
  }

  Future<void> _markSeen() async {
    try {
      await sb.from('status_views').upsert(
          {'status_id': items[i]['id'], 'viewer_id': me},
          onConflict: 'status_id,viewer_id', ignoreDuplicates: true);
    } catch (_) {}
  }

  Future<void> _loadViews() async {
    try {
      final r = await sb
          .from('status_views')
          .select('viewer_id')
          .eq('status_id', items[i]['id']);
      if (mounted) {
        setState(() => viewers = [for (final x in r) x['viewer_id'] as String]);
      }
    } catch (_) {}
  }

  void _next() {
    if (!mounted) return;
    if (i < items.length - 1) {
      setState(() => i++);
      _show();
    } else {
      Navigator.pop(context);
    }
  }

  void _prev() {
    if (i > 0) {
      setState(() => i--);
      _show();
    } else {
      ac.forward(from: 0);
    }
  }

  Future<void> _showViewers() async {
    ac.stop();
    await showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          Padding(
              padding: const EdgeInsets.all(16),
              child: Text('${viewers.length} ne dekha',
                  style: const TextStyle(fontWeight: FontWeight.bold))),
          for (final v in viewers)
            ListTile(
                leading: const Icon(Icons.visibility, color: teal),
                title: Text(widget.names[v] ?? '...')),
        ]),
      ),
    );
    if (mounted) ac.forward();
  }

  Future<void> _delete() async {
    ac.stop();
    try {
      await sb.from('statuses').delete().eq('id', items[i]['id']);
      items.removeAt(i);
      if (items.isEmpty) {
        if (mounted) Navigator.pop(context);
        return;
      }
      if (i >= items.length) i = items.length - 1;
      if (mounted) setState(() {});
      _show();
    } catch (e) {
      if (mounted) snack(context, 'Delete nahi hua: $e');
      ac.forward();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = items[i];
    final isText = s['type'] == 'text';
    final bg = isText
        ? statusColors[((s['bg_color'] ?? 0) as int) % statusColors.length]
        : Colors.black;
    final cap = (s['content'] ?? '').toString();
    return Scaffold(
      backgroundColor: bg,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) {
          final w = MediaQuery.of(context).size.width;
          if (d.globalPosition.dx < w / 3) {
            _prev();
          } else {
            _next();
          }
        },
        onLongPressStart: (_) => ac.stop(),
        onLongPressEnd: (_) => ac.forward(),
        child: SafeArea(
          child: Stack(children: [
            Positioned.fill(
              child: isText
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(cap,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 28,
                                fontWeight: FontWeight.bold)),
                      ),
                    )
                  : Column(children: [
                      const SizedBox(height: 72),
                      Expanded(
                        child: Image.network(
                            (s['media_url'] ?? '').toString(),
                            width: double.infinity,
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => const Center(
                                child: Icon(Icons.broken_image,
                                    color: Colors.white, size: 64))),
                      ),
                      if (cap.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 56),
                          child: Text(cap,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 18)),
                        )
                      else
                        const SizedBox(height: 56),
                    ]),
            ),
            Positioned(
              top: 8,
              left: 8,
              right: 8,
              child: Column(children: [
                AnimatedBuilder(
                  animation: ac,
                  builder: (_, __) => Row(children: [
                    for (var k = 0; k < items.length; k++)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: LinearProgressIndicator(
                            value: k < i ? 1.0 : (k == i ? ac.value : 0.0),
                            minHeight: 3,
                            backgroundColor: Colors.white24,
                            color: Colors.white,
                          ),
                        ),
                      ),
                  ]),
                ),
                const SizedBox(height: 6),
                Row(children: [
                  Expanded(
                    child: Text(
                        '${widget.ownerName} • ${statusTime(s['created_at'].toString())}',
                        style: const TextStyle(color: Colors.white)),
                  ),
                  IconButton(
                      icon: const Icon(Icons.close, color: Colors.white),
                      onPressed: () => Navigator.pop(context)),
                ]),
              ]),
            ),
            if (widget.mine)
              Positioned(
                bottom: 8,
                left: 8,
                right: 8,
                child: Row(children: [
                  TextButton.icon(
                    onPressed: _showViewers,
                    icon: const Icon(Icons.visibility, color: Colors.white),
                    label: Text('${viewers.length}',
                        style: const TextStyle(color: Colors.white)),
                  ),
                  const Spacer(),
                  IconButton(
                      icon: const Icon(Icons.delete, color: Colors.white),
                      onPressed: _delete),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ TEXT STATUS

class TextStatusPage extends StatefulWidget {
  const TextStatusPage({super.key});
  @override
  State<TextStatusPage> createState() => _TextStatusPageState();
}

class _TextStatusPageState extends State<TextStatusPage> {
  final ctrl = TextEditingController();
  int c = 0;
  bool busy = false;

  Future<void> _post() async {
    final t = ctrl.text.trim();
    if (t.isEmpty) return;
    setState(() => busy = true);
    try {
      await sb.from('statuses').insert(
          {'owner_id': me, 'type': 'text', 'content': t, 'bg_color': c});
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) snack(context, 'Status nahi laga: $e');
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: statusColors[c],
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.palette),
            onPressed: () => setState(() => c = (c + 1) % statusColors.length),
          ),
        ],
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: TextField(
            controller: ctrl,
            autofocus: true,
            maxLines: null,
            textAlign: TextAlign.center,
            cursorColor: Colors.white,
            style: const TextStyle(
                color: Colors.white, fontSize: 28, fontWeight: FontWeight.bold),
            decoration: const InputDecoration(
              border: InputBorder.none,
              hintText: 'Status likhein',
              hintStyle: TextStyle(color: Colors.white54),
            ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: busy ? null : _post,
        child: const Icon(Icons.send),
      ),
    );
  }
}
