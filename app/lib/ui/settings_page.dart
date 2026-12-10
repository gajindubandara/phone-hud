// The phone's own settings (long press anywhere): the agent's address and rotation, and the connection's state.

import 'package:material_ui/material_ui.dart';

import '../data/topics.dart';
import '../widgets/common.dart';

/// Rotation: the layout's choice (set in the editor), or this phone's own.
const rotationChoices = {'layout': 'As in layout', 'auto': 'Auto', 'portrait': 'Portrait', 'landscape': 'Landscape'};

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _address;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _address = TextEditingController(text: Hud.of(context).link.address);
  }

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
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
          const Text('Computer address', style: TextStyle(color: softText)),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _address,
                decoration: const InputDecoration(hintText: '127.0.0.1:47801'),
                keyboardType: TextInputType.url,
              ),
            ),
            const SizedBox(width: 12),
            FilledButton(
              onPressed: () {
                FocusScope.of(context).unfocus();
                link.setAddress(_address.text);
              },
              child: const Text('Connect'),
            ),
          ]),
          const SizedBox(height: 6),
          const Text('Over USB: run "adb reverse tcp:47801 tcp:47801" on the computer and keep 127.0.0.1:47801.',
              style: TextStyle(color: dimText, fontSize: 12)),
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
          _info('State', switch (link.state) {
            LinkState.online => 'Connected',
            LinkState.connecting => 'Connecting…',
            LinkState.offline => 'Not connected',
          }),
          _info('Computer', link.machineId == null ? '—' : hud.layout.machineName(link.machineId)),
          if (link.lastError != null && !link.online) _info('Last problem', link.lastError!),
          _info('Shared screens revision', '${hud.layout.shared?['revision'] ?? '—'}'),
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
