// Pairing with a computer (CONNECTION §5, SECURITY §2): pick it (found on Wi-Fi, the USB cable, or a typed
// address), compare the certificate check code with the one the computer shows, type the 6-digit code.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../connection/agent_client.dart';
import '../connection/finder.dart';
import '../connection/link.dart';
import '../connection/secrets.dart';
import '../platform.dart';
import '../widgets/common.dart';

class PairPage extends StatefulWidget {
  const PairPage({super.key});

  @override
  State<PairPage> createState() => _PairPageState();
}

class _PairPageState extends State<PairPage> {
  final _typed = TextEditingController();
  Timer? _probe;

  @override
  void initState() {
    super.initState();
    // Ask again every few seconds while this page is open, so a computer that just started shows up quickly.
    _probe = Timer.periodic(const Duration(seconds: 4), (_) => Hud.of(context).link.finder.probe());
  }

  @override
  void dispose() {
    _probe?.cancel();
    _typed.dispose();
    super.dispose();
  }

  void _pair(String address) => showDialog<void>(context: context, builder: (_) => _PairDialog(address: address))
      .then((_) {
        if (mounted && Hud.of(context).link.problem == LinkProblem.none) Navigator.of(context).maybePop();
      });

  @override
  Widget build(BuildContext context) {
    final link = Hud.of(context).link;
    return Scaffold(
      appBar: AppBar(title: const Text('Pair with a computer')),
      body: ListenableBuilder(
        listenable: link.finder,
        builder: (context, _) => ListView(padding: const EdgeInsets.all(16), children: [
          const Text('On the computer, choose "Pair a phone…" in the HUD tray icon. Then pick it here.',
              style: TextStyle(color: softText)),
          const SizedBox(height: 16),
          const Text('Found on Wi-Fi', style: TextStyle(color: dimText)),
          if (link.finder.found.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Text('Looking…  (the computer must be on and on the same Wi-Fi)', style: TextStyle(color: dimText)),
            ),
          for (final Found f in link.finder.found.values)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.wifi),
              title: Text(f.name),
              subtitle: Text(f.address),
              trailing: link.paired.containsKey(f.id) ? const Text('paired', style: TextStyle(color: okColor)) : null,
              onTap: () => _pair(f.address),
            ),
          const Divider(height: 28),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.usb),
            title: const Text('Over the USB cable'),
            subtitle: const Text('Plug the phone into the computer with USB debugging on; HUD sets up the cable by itself'),
            onTap: () => _pair(Link.usbAddress),
          ),
          const Divider(height: 28),
          const Text('Or type its address', style: TextStyle(color: dimText)),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _typed,
                decoration: const InputDecoration(hintText: '192.168.1.20:47801'),
                keyboardType: TextInputType.url,
              ),
            ),
            const SizedBox(width: 12),
            FilledButton(
              onPressed: () {
                final a = _typed.text.trim();
                if (a.isEmpty) return;
                FocusScope.of(context).unfocus();
                _pair(a.contains(':') ? a : '$a:47801');
              },
              child: const Text('Pair'),
            ),
          ]),
        ]),
      ),
    );
  }
}

class _PairDialog extends StatefulWidget {
  const _PairDialog({required this.address});
  final String address;

  @override
  State<_PairDialog> createState() => _PairDialogState();
}

class _PairDialogState extends State<_PairDialog> {
  final _code = TextEditingController();
  late final AgentClient _client = AgentClient(widget.address, pin: Pin()); // keeps the first certificate it sees
  Map<String, dynamic>? _info;
  String? _error;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _look();
  }

  @override
  void dispose() {
    _client.close();
    _code.dispose();
    super.dispose();
  }

  Future<void> _look() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final info = await _client.getJson('/api/info');
      if (!mounted) return;
      setState(() => _info = info);
    } catch (e) {
      if (mounted) setState(() => _error = 'No HUD computer answers at ${widget.address}.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() async {
    final code = _code.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() => _error = 'The code has 6 digits.');
      return;
    }
    final link = Hud.of(context).link;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final (status, body) = await _client.postJson('/api/pair', {'code': code, 'device': await deviceName()});
      if (!mounted) return;
      if (status == 200) {
        final m = body['machine'] as Map<String, dynamic>;
        await link.adopt(
          PairedMachine(
              id: m['id'] as String,
              name: m['name'] as String,
              key: body['key'] as String,
              fingerprint: _client.pin.fingerprint!),
          widget.address,
        );
        if (mounted) Navigator.of(context).pop();
        return;
      }
      setState(() => _error = '${body['detail'] ?? 'Refused ($status)'}');
    } catch (e) {
      if (mounted) setState(() => _error = 'The computer stopped answering: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    final fp = _client.pin.fingerprint;
    // Scrollable as a whole: in landscape the keyboard leaves little room.
    return AlertDialog(
      scrollable: true,
      title: Text(info == null ? 'Pairing' : 'Pair with ${info['name']}'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (info == null && _busy) const Text('Connecting…'),
          if (info != null && fp != null) ...[
            const Text('Check that the computer shows the same check code:', style: TextStyle(color: softText)),
            const SizedBox(height: 6),
            Text(checkCode(fp), style: const TextStyle(fontSize: 28, letterSpacing: 2, fontFeatures: [FontFeature.tabularFigures()])),
            const SizedBox(height: 14),
            if (info['pairing'] != true)
              const Text('Pairing is closed on that computer. Choose "Pair a phone…" in its HUD tray icon, then '
                  'type the code it shows.', style: TextStyle(color: upColor)),
            const SizedBox(height: 8),
            TextField(
              controller: _code,
              keyboardType: TextInputType.number,
              maxLength: 6,
              decoration: const InputDecoration(labelText: '6-digit code from the computer'),
              onSubmitted: (_) => _send(),
            ),
          ],
          if (_error != null) Text(_error!, style: const TextStyle(color: warnColor)),
        ]),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        if (info == null && !_busy) TextButton(onPressed: _look, child: const Text('Try again')),
        if (info != null) FilledButton(onPressed: _busy ? null : _send, child: const Text('Pair')),
      ],
    );
  }
}
