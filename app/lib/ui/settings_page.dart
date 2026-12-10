// The phone's own settings (long press anywhere): paired computers, rotation, the connection's state, and an
// advanced address field for networks where discovery doesn't get through.

import 'package:material_ui/material_ui.dart';

import '../connection/link.dart';
import '../connection/secrets.dart';
import '../data/topics.dart';
import '../widgets/common.dart';
import 'pair_page.dart';

/// Rotation: the layout's choice (set in the editor), or this phone's own.
const rotationChoices = {'layout': 'As in layout', 'auto': 'Auto', 'portrait': 'Portrait', 'landscape': 'Landscape'};

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _address;
  bool _advanced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _address = TextEditingController(text: Hud.of(context).link.manualAddress);
  }

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _forget(Link link, PairedMachine m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Forget ${m.name}?'),
        content: const Text('This phone stops using it. Remove the phone in the computer\'s editor too.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Forget')),
        ],
      ),
    );
    if (ok == true) await link.forget(m.id);
  }

  @override
  Widget build(BuildContext context) {
    final hud = Hud.of(context);
    final link = hud.link;
    return Scaffold(
      appBar: AppBar(title: const Text('HUD settings')),
      body: ListenableBuilder(
        listenable: Listenable.merge([link, hud.layout]),
        builder: (context, _) => ListView(padding: const EdgeInsets.all(16), children: [
          const Text('Computers', style: TextStyle(color: softText)),
          for (final m in link.paired.values)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.circle, size: 14, color: link.via(m.id) != null ? okColor : dimText),
              title: Text(m.name + (m.id == link.machineId ? ' (selected)' : '')),
              subtitle: Text('Check code ${checkCode(m.fingerprint)}'
                  '${link.via(m.id) == null ? '' : ' · ${link.via(m.id)}'}'),
              trailing: IconButton(
                  tooltip: 'Forget', icon: const Icon(Icons.link_off), onPressed: () => _forget(link, m)),
            ),
          if (link.paired.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('None paired yet.', style: TextStyle(color: dimText)),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonal(
              onPressed: () =>
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PairPage())),
              child: const Text('Pair with a computer'),
            ),
          ),
          const SizedBox(height: 20),
          const Text('Rotation', style: TextStyle(color: softText)),
          const SizedBox(height: 6),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [
              for (final e in rotationChoices.entries) ButtonSegment(value: e.key, label: Text(e.value)),
            ],
            selected: {link.rotation},
            onSelectionChanged: (s) => link.setRotation(s.first),
          ),
          const SizedBox(height: 24),
          const Text('Connection', style: TextStyle(color: softText)),
          const SizedBox(height: 6),
          _info('State', switch ((link.problem, link.state)) {
            (LinkProblem.notPaired, _) => 'Not paired',
            (LinkProblem.identityChanged, _) => 'Identity changed: pair again',
            (_, LinkState.online) => 'Connected',
            (_, LinkState.connecting) => 'Connecting…',
            (_, LinkState.offline) => 'Not connected',
          }),
          _info('Computer', link.machineId == null ? '—' : hud.layout.machineName(link.machineId)),
          _info('Versions', 'app ${Link.appVersion}'
              '${link.agentVersion == null ? '' : ' · HUD on the computer ${link.agentVersion}'}'),
          if (link.agentOld)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('HUD on this computer is older than the app: install the new HUD zip there.',
                  style: TextStyle(color: warnColor)),
            ),
          if (link.lastError != null && !link.online) _info('Last problem', link.lastError!),
          _info('Shared screens revision', '${hud.layout.shared?['revision'] ?? '—'}'),
          const SizedBox(height: 16),
          TextButton(
            onPressed: () => setState(() => _advanced = !_advanced),
            child: Text(_advanced ? 'Hide advanced' : 'Advanced'),
          ),
          if (_advanced) ...[
            const Text('Computer address', style: TextStyle(color: softText)),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _address,
                  decoration: const InputDecoration(hintText: '192.168.1.20:47801'),
                  keyboardType: TextInputType.url,
                ),
              ),
              const SizedBox(width: 12),
              FilledButton(
                onPressed: () {
                  FocusScope.of(context).unfocus();
                  link.setManualAddress(_address.text);
                },
                child: const Text('Use'),
              ),
            ]),
            const SizedBox(height: 6),
            const Text(
                'Only if the computer isn\'t found by itself (some routers block discovery). The USB cable and the '
                'last address are always tried first.',
                style: TextStyle(color: dimText, fontSize: 12)),
          ],
        ]),
      ),
    );
  }

  Widget _info(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 170, child: Text(k, style: const TextStyle(color: dimText))),
          Expanded(child: Text(v)),
        ]),
      );
}
