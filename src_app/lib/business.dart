import 'dart:typed_data';

import 'package:file_picker/file_picker.dart' as fp;
import 'package:flutter/material.dart';

import 'common.dart';

InputDecoration deco(String label, {String? hint}) => InputDecoration(
    labelText: label, hintText: hint, border: const OutlineInputBorder());

// ------------------------------------------------------------ BUSINESS

class BusinessPage extends StatefulWidget {
  const BusinessPage({super.key});
  @override
  State<BusinessPage> createState() => _BusinessPageState();
}

class _BusinessPageState extends State<BusinessPage> {
  bool loading = true, isBiz = false, greet = false, away = false;
  final name = TextEditingController();
  final category = TextEditingController();
  final address = TextEditingController();
  final hours = TextEditingController();
  final desc = TextEditingController();
  final greetText = TextEditingController();
  final awayText = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final p = await sb.from('profiles').select().eq('id', me).single();
      isBiz = p['is_business'] == true;
      greet = p['greeting_enabled'] == true;
      away = p['away_enabled'] == true;
      name.text = (p['biz_name'] ?? '').toString();
      category.text = (p['biz_category'] ?? '').toString();
      address.text = (p['biz_address'] ?? '').toString();
      hours.text = (p['biz_hours'] ?? '').toString();
      desc.text = (p['biz_description'] ?? '').toString();
      greetText.text = (p['greeting_text'] ?? '').toString();
      awayText.text = (p['away_text'] ?? '').toString();
    } catch (e) {
      if (mounted) snack(context, 'Load nahi hua: $e');
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _save() async {
    try {
      await sb.from('profiles').update({
        'is_business': isBiz,
        'biz_name': name.text.trim(),
        'biz_category': category.text.trim(),
        'biz_address': address.text.trim(),
        'biz_hours': hours.text.trim(),
        'biz_description': desc.text.trim(),
        'greeting_enabled': greet,
        'greeting_text': greetText.text.trim(),
        'away_enabled': away,
        'away_text': awayText.text.trim(),
      }).eq('id', me);
      if (mounted) snack(context, 'Save ho gaya');
    } catch (e) {
      if (mounted) snack(context, 'Save nahi hua: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 12);
    return Scaffold(
      appBar: AppBar(title: const Text('My Business')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              SwitchListTile(
                title: const Text('Business account'),
                subtitle: const Text(
                    'Dusre log aapki business profile aur catalog dekh sakenge'),
                value: isBiz,
                onChanged: (v) => setState(() => isBiz = v),
              ),
              if (isBiz) ...[
                gap,
                TextField(controller: name, decoration: deco('Business ka naam')),
                gap,
                TextField(
                    controller: category,
                    decoration: deco('Category', hint: 'Jaise Kapray, Khana')),
                gap,
                TextField(controller: address, decoration: deco('Address')),
                gap,
                TextField(
                    controller: hours,
                    decoration: deco('Timing', hint: 'Mon-Sat 9am-8pm')),
                gap,
                TextField(
                    controller: desc,
                    maxLines: 3,
                    decoration: deco('Business ke baare mein')),
                const Divider(height: 32),
                const Text('Auto messages',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                SwitchListTile(
                  title: const Text('Greeting message'),
                  subtitle: const Text(
                      'Customer ka message aane par (24 ghante mein ek baar)'),
                  value: greet,
                  onChanged: (v) => setState(() => greet = v),
                ),
                if (greet)
                  TextField(
                      controller: greetText,
                      maxLines: 3,
                      decoration: deco('Greeting text')),
                SwitchListTile(
                  title: const Text('Away message'),
                  subtitle: const Text(
                      'Jab aap band/busy hon: har customer ko 12 ghante mein ek baar. Wapas aakar band kar dein'),
                  value: away,
                  onChanged: (v) => setState(() => away = v),
                ),
                if (away)
                  TextField(
                      controller: awayText,
                      maxLines: 3,
                      decoration: deco('Away text')),
              ],
              gap,
              FilledButton(onPressed: _save, child: const Text('Save')),
            ]),
    );
  }
}

// ------------------------------------------------------------ CATALOG

class CatalogPage extends StatefulWidget {
  final String ownerId, ownerName;
  final bool pick;
  const CatalogPage(
      {super.key,
      required this.ownerId,
      required this.ownerName,
      this.pick = false});
  @override
  State<CatalogPage> createState() => _CatalogPageState();
}

class _CatalogPageState extends State<CatalogPage> {
  List<Map<String, dynamic>> items = [];
  bool loading = true;
  String? error;
  bool get mine => widget.ownerId == me;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await sb
          .from('products')
          .select()
          .eq('owner_id', widget.ownerId)
          .order('created_at', ascending: false);
      items = List<Map<String, dynamic>>.from(r);
      error = null;
    } catch (e) {
      error = '$e';
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _edit(Map<String, dynamic>? p) async {
    final ok = await Navigator.push<bool>(context,
        MaterialPageRoute(builder: (_) => ProductEditPage(product: p)));
    if (ok == true) _load();
  }

  Future<void> _delete(Map<String, dynamic> p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Product delete karein?'),
        content: Text(p['name'].toString()),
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
      await sb.from('products').delete().eq('id', p['id']);
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.pick
        ? 'Product chunein'
        : (mine ? 'My Catalog' : '${widget.ownerName} ka Catalog');
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      floatingActionButton: mine && !widget.pick
          ? FloatingActionButton(
              onPressed: () => _edit(null), child: const Icon(Icons.add))
          : null,
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : error != null
              ? Center(child: Text('Error: $error'))
              : items.isEmpty
                  ? Center(
                      child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                          mine
                              ? 'Abhi koi product nahi. + dabakar add karein'
                              : 'Catalog khali hai',
                          textAlign: TextAlign.center),
                    ))
                  : ListView.builder(
                      padding: const EdgeInsets.all(8),
                      itemCount: items.length,
                      itemBuilder: (c, i) {
                        final p = items[i];
                        final img = (p['image_url'] ?? '').toString();
                        return Card(
                          child: ListTile(
                            leading: img.isEmpty
                                ? const Icon(Icons.inventory_2, size: 40)
                                : ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Image.network(img,
                                        width: 56,
                                        height: 56,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) =>
                                            const Icon(Icons.broken_image)),
                                  ),
                            title: Text(p['name'].toString()),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if ((p['price'] ?? '').toString().isNotEmpty)
                                  Text(p['price'].toString(),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: teal)),
                                if ((p['description'] ?? '').toString().isNotEmpty)
                                  Text(p['description'].toString(),
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis),
                              ],
                            ),
                            trailing: mine && !widget.pick
                                ? Row(mainAxisSize: MainAxisSize.min, children: [
                                    IconButton(
                                        icon: const Icon(Icons.edit),
                                        onPressed: () => _edit(p)),
                                    IconButton(
                                        icon: const Icon(Icons.delete,
                                            color: Colors.red),
                                        onPressed: () => _delete(p)),
                                  ])
                                : null,
                            onTap: widget.pick
                                ? () => Navigator.pop(context, p)
                                : null,
                          ),
                        );
                      },
                    ),
    );
  }
}

class ProductEditPage extends StatefulWidget {
  final Map<String, dynamic>? product;
  const ProductEditPage({super.key, this.product});
  @override
  State<ProductEditPage> createState() => _ProductEditPageState();
}

class _ProductEditPageState extends State<ProductEditPage> {
  final name = TextEditingController();
  final price = TextEditingController();
  final desc = TextEditingController();
  Uint8List? newImage;
  String? newName, imageUrl;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    if (p != null) {
      name.text = (p['name'] ?? '').toString();
      price.text = (p['price'] ?? '').toString();
      desc.text = (p['description'] ?? '').toString();
      imageUrl = p['image_url']?.toString();
    }
  }

  Future<void> _pick() async {
    try {
      final files = await fp.FilePicker.pickFiles(type: fp.FileType.image);
      if (files.isEmpty) return;
      final f = files.first;
      final b = await f.readAsBytes();
      setState(() {
        newImage = b;
        newName = f.name;
      });
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
  }

  Future<void> _save() async {
    if (name.text.trim().isEmpty) {
      snack(context, 'Product ka naam likhein');
      return;
    }
    setState(() => busy = true);
    try {
      var url = imageUrl;
      if (newImage != null) url = await uploadMedia(newImage!, newName ?? 'p.jpg');
      final data = {
        'name': name.text.trim(),
        'price': price.text.trim(),
        'description': desc.text.trim(),
        'image_url': url,
      };
      if (widget.product == null) {
        await sb.from('products').insert({...data, 'owner_id': me});
      } else {
        await sb.from('products').update(data).eq('id', widget.product!['id']);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) snack(context, 'Save nahi hua: $e');
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 12);
    Widget img;
    if (newImage != null) {
      img = Image.memory(newImage!, height: 160, fit: BoxFit.cover);
    } else if ((imageUrl ?? '').isNotEmpty) {
      img = Image.network(imageUrl!, height: 160, fit: BoxFit.cover);
    } else {
      img = const Icon(Icons.image, size: 80, color: Colors.grey);
    }
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.product == null ? 'Naya product' : 'Product edit')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Center(child: img),
        TextButton.icon(
            onPressed: _pick,
            icon: const Icon(Icons.photo),
            label: const Text('Photo chunein')),
        gap,
        TextField(controller: name, decoration: deco('Naam')),
        gap,
        TextField(
            controller: price, decoration: deco('Qeemat', hint: 'Rs 1500')),
        gap,
        TextField(
            controller: desc, maxLines: 4, decoration: deco('Detail')),
        gap,
        FilledButton(
            onPressed: busy ? null : _save,
            child: Text(busy ? 'Ruk jayein...' : 'Save')),
      ]),
    );
  }
}

// ------------------------------------------------------------ QUICK REPLIES

class QuickRepliesPage extends StatefulWidget {
  const QuickRepliesPage({super.key});
  @override
  State<QuickRepliesPage> createState() => _QuickRepliesPageState();
}

class _QuickRepliesPageState extends State<QuickRepliesPage> {
  List<Map<String, dynamic>> items = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await sb
          .from('quick_replies')
          .select()
          .eq('owner_id', me)
          .order('shortcut');
      items = List<Map<String, dynamic>>.from(r);
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _add() async {
    final sc = TextEditingController();
    final msg = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Naya quick reply'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: sc,
              decoration:
                  const InputDecoration(labelText: 'Shortcut', prefixText: '/')),
          TextField(
              controller: msg,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Message')),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Save')),
        ],
      ),
    );
    final short = sc.text.trim().replaceAll('/', '').toLowerCase();
    if (ok != true || short.isEmpty || msg.text.trim().isEmpty) return;
    try {
      await sb.from('quick_replies').insert(
          {'owner_id': me, 'shortcut': short, 'message': msg.text.trim()});
    } catch (e) {
      if (mounted) snack(context, 'Save nahi hua (shortcut pehle se hai?): $e');
    }
    _load();
  }

  Future<void> _delete(Map<String, dynamic> r) async {
    try {
      await sb.from('quick_replies').delete().eq('id', r['id']);
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Quick replies')),
      floatingActionButton:
          FloatingActionButton(onPressed: _add, child: const Icon(Icons.add)),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : items.isEmpty
              ? const Center(
                  child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                      'Chat mein / likhein to ye shortcuts dikhengi. + dabakar pehla banayein',
                      textAlign: TextAlign.center),
                ))
              : ListView.separated(
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (c, i) {
                    final r = items[i];
                    return ListTile(
                      title: Text('/${r['shortcut']}',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, color: teal)),
                      subtitle: Text(r['message'].toString(),
                          maxLines: 2, overflow: TextOverflow.ellipsis),
                      trailing: IconButton(
                          icon: const Icon(Icons.delete, color: Colors.red),
                          onPressed: () => _delete(r)),
                    );
                  },
                ),
    );
  }
}

// ------------------------------------------------------------ BROADCAST

class BroadcastPage extends StatefulWidget {
  const BroadcastPage({super.key});
  @override
  State<BroadcastPage> createState() => _BroadcastPageState();
}

class _BroadcastPageState extends State<BroadcastPage> {
  List<Map<String, dynamic>> lists = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await sb
          .from('broadcast_lists')
          .select()
          .eq('owner_id', me)
          .order('created_at');
      lists = List<Map<String, dynamic>>.from(r);
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _create() async {
    final ok = await Navigator.push<bool>(context,
        MaterialPageRoute(builder: (_) => const BroadcastCreatePage()));
    if (ok == true) _load();
  }

  Future<void> _delete(Map<String, dynamic> l) async {
    try {
      await sb.from('broadcast_lists').delete().eq('id', l['id']);
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Broadcast lists')),
      floatingActionButton: FloatingActionButton(
          onPressed: _create, child: const Icon(Icons.add)),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : lists.isEmpty
              ? const Center(
                  child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                      'Ek message kai logon ko alag alag bhejne ke liye list banayein (+)',
                      textAlign: TextAlign.center),
                ))
              : ListView.separated(
                  itemCount: lists.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (c, i) {
                    final l = lists[i];
                    final n = (l['members'] as List).length;
                    return ListTile(
                      leading: const CircleAvatar(child: Icon(Icons.campaign)),
                      title: Text(l['name'].toString()),
                      subtitle: Text('$n log'),
                      trailing: IconButton(
                          icon: const Icon(Icons.delete, color: Colors.red),
                          onPressed: () => _delete(l)),
                      onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => BroadcastSendPage(list: l))),
                    );
                  },
                ),
    );
  }
}

class BroadcastCreatePage extends StatefulWidget {
  const BroadcastCreatePage({super.key});
  @override
  State<BroadcastCreatePage> createState() => _BroadcastCreatePageState();
}

class _BroadcastCreatePageState extends State<BroadcastCreatePage> {
  final name = TextEditingController();
  List<Map<String, dynamic>> users = [];
  final selected = <String>{};
  bool loading = true;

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
      snack(context, 'List ka naam aur kam az kam 1 banda chunein');
      return;
    }
    try {
      await sb.from('broadcast_lists').insert({
        'owner_id': me,
        'name': name.text.trim(),
        'members': selected.toList(),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) snack(context, 'Save nahi hua: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Nayi broadcast list'), actions: [
        TextButton(onPressed: _save, child: const Text('Save')),
      ]),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : Column(children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: TextField(controller: name, decoration: deco('List ka naam')),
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

class BroadcastSendPage extends StatefulWidget {
  final Map<String, dynamic> list;
  const BroadcastSendPage({super.key, required this.list});
  @override
  State<BroadcastSendPage> createState() => _BroadcastSendPageState();
}

class _BroadcastSendPageState extends State<BroadcastSendPage> {
  final text = TextEditingController();
  bool busy = false;

  Future<void> _send() async {
    final t = text.text.trim();
    if (t.isEmpty) return;
    final members = List<String>.from(widget.list['members'] as List);
    setState(() => busy = true);
    try {
      await sb.from('messages').insert([
        for (final id in members)
          {'sender_id': me, 'receiver_id': id, 'content': t, 'type': 'text'}
      ]);
      text.clear();
      if (mounted) snack(context, '${members.length} logon ko bhej diya');
    } catch (e) {
      if (mounted) snack(context, 'Send nahi hua: $e');
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final n = (widget.list['members'] as List).length;
    return Scaffold(
      appBar: AppBar(title: Text(widget.list['name'].toString())),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          Text('Ye message $n logon ko alag alag chat mein jayega',
              style: const TextStyle(color: Colors.grey)),
          const SizedBox(height: 12),
          TextField(
              controller: text, maxLines: 6, decoration: deco('Message')),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: busy ? null : _send,
              icon: const Icon(Icons.send),
              label: Text(busy ? 'Bhej raha hai...' : 'Sabko bhejein'),
            ),
          ),
        ]),
      ),
    );
  }
}

// ------------------------------------------------------------ PEER INFO

class PeerInfoPage extends StatefulWidget {
  final String peerId, peerName;
  const PeerInfoPage({super.key, required this.peerId, required this.peerName});
  @override
  State<PeerInfoPage> createState() => _PeerInfoPageState();
}

class _PeerInfoPageState extends State<PeerInfoPage> {
  Map<String, dynamic>? p;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      p = await sb.from('profiles').select().eq('id', widget.peerId).single();
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
    if (mounted) setState(() => loading = false);
  }

  Widget _row(IconData icon, String label, dynamic v) {
    final s = (v ?? '').toString();
    if (s.isEmpty) return const SizedBox.shrink();
    return ListTile(
      leading: Icon(icon, color: teal),
      title: Text(s),
      subtitle: Text(label),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isBiz = p?['is_business'] == true;
    return Scaffold(
      appBar: AppBar(title: Text(widget.peerName)),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              Center(
                child: CircleAvatar(
                    radius: 40,
                    child: Text(
                        widget.peerName.isEmpty
                            ? '?'
                            : widget.peerName[0].toUpperCase(),
                        style: const TextStyle(fontSize: 32))),
              ),
              const SizedBox(height: 12),
              Center(
                  child: Text(widget.peerName,
                      style: const TextStyle(
                          fontSize: 22, fontWeight: FontWeight.bold))),
              Center(child: Text((p?['email'] ?? '').toString())),
              const Divider(height: 32),
              if (!isBiz) const Center(child: Text('Ye regular account hai')),
              if (isBiz) ...[
                _row(Icons.storefront, 'Business', p?['biz_name']),
                _row(Icons.category, 'Category', p?['biz_category']),
                _row(Icons.place, 'Address', p?['biz_address']),
                _row(Icons.schedule, 'Timing', p?['biz_hours']),
                _row(Icons.info, 'About', p?['biz_description']),
                const SizedBox(height: 12),
                FilledButton.icon(
                  icon: const Icon(Icons.inventory_2),
                  label: const Text('Catalog dekhein'),
                  onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => CatalogPage(
                              ownerId: widget.peerId,
                              ownerName: widget.peerName))),
                ),
              ],
            ]),
    );
  }
}
