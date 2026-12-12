// The phone's own settings (long press anywhere): paired computers, rotation, the connection's state, and an
// advanced address field for networks where discovery doesn't get through.

import 'package:material_ui/material_ui.dart';

import '../connection/link.dart';
import '../connection/secrets.dart';
import '../data/app_update.dart';
import '../data/battery_care.dart';
import '../data/phone_status.dart';
import '../data/dark_off.dart';
import '../data/home_mode.dart';
import '../data/topics.dart';
import '../platform.dart';
import '../widgets/common.dart';
import 'pair_page.dart';
import 'update_dialog.dart';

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
  void initState() {
    super.initState();
    darkOff.settingsOpen = true; // show the light now, to help pick the dark level
  }

  @override
  void dispose() {
    darkOff.settingsOpen = false;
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
      body: Listener(
        onPointerDown: (_) => darkOff.touched(), // using the settings in the dark starts the countdown again
        child: SafeArea(
          child: ListenableBuilder(
            listenable: Listenable.merge([link, hud.layout, appUpdate]),
            builder: (context, _) => LayoutBuilder(
              builder: (context, box) {
                final two = box.maxWidth >= 600; // landscape: two columns of cards
                final left = [_computers(link, hud), _display(link, hud)];
                final right = [_connection(link, hud), _darkCard(link, hud), _batteryCard(link, hud), _advancedCard(link)];
                Widget column(List<Widget> cards) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final c in cards) ...[c, const SizedBox(height: 10)],
                  ],
                );
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                      child: Row(
                        children: [
                          Pill(
                            onTap: () => Navigator.of(context).pop(),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [Icon(Icons.arrow_back_rounded, size: 15), SizedBox(width: 6), Text('Back')],
                            ),
                          ),
                          const Expanded(
                            child: Text(
                              'HUD settings',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xBFFFFFFF)),
                            ),
                          ),
                          const SizedBox(width: 70),
                        ],
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                        child: two
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: column(left)),
                                  const SizedBox(width: 10),
                                  Expanded(child: column(right)),
                                ],
                              )
                            : column([...left, ...right]),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// Screen off in the dark (data/dark_off.dart): on/off, after how long, how dark, and the light now.
  Widget _darkCard(Link link, Hud hud) {
    final o = Map<String, dynamic>.of((hud.layout.phoneOptions['darkOff'] as Map<String, dynamic>?) ?? const {});
    final on = o['enabled'] == true;
    final mins = ((o['minutes'] as num?) ?? 5).toInt(), lux = ((o['darkLux'] as num?) ?? 3).toInt();
    Future<void> set(String k, Object v) async {
      final next = {'enabled': on, 'minutes': mins, 'darkLux': lux, k: v};
      if (await hud.layout.setPhoneOption('darkOff', next)) link.syncLayout();
    }

    final minChoices = {2, 5, 10, 15, mins}.toList()..sort();
    final luxChoices = {1, 3, 10, 30, lux}.toList()..sort();
    return ListenableBuilder(
      listenable: darkOff,
      builder: (context, _) => _Card(
        title: 'Screen off in the dark',
        trailing: Segmented<bool>(
          size: 12,
          items: const [(true, 'On', Colors.white), (false, 'Off', Colors.white)],
          value: on,
          onChanged: (v) async {
            await set('enabled', v);
            if (v && !darkOff.allowed) await darkOffAsk();
          },
        ),
        children: [
          if (!darkOff.hasSensor)
            const Text('This phone has no light sensor.', style: TextStyle(color: warnColor, fontSize: 12))
          else ...[
            _info('Light now', darkOff.lux == null ? '…' : '${darkOff.lux!.round()} lux', mono: true),
            if (darkOff.left != null) _info('Screen off in', countdownText(darkOff.left!), mono: true),
            const SizedBox(height: 8),
            const _Caption('After darkness of'),
            Segmented<int>(
              size: 12,
              items: [for (final m in minChoices) (m, '$m min', Colors.white)],
              value: mins,
              onChanged: (v) => set('minutes', v),
            ),
            const SizedBox(height: 12),
            const _Caption('Dark is below'),
            Segmented<int>(
              size: 12,
              items: [for (final l in luxChoices) (l, '$l lux', Colors.white)],
              value: lux,
              onChanged: (v) => set('darkLux', v),
            ),
            const SizedBox(height: 10),
            Pill(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              onTap: darkOff.lux == null ? null : () => set('darkLux', (darkOff.lux! * 1.5).ceil().clamp(1, 200) + 1),
              child: const Text('This is dark: use the light now', style: TextStyle(fontWeight: FontWeight.w600)),
            ),
            const SizedBox(height: 8),
            Text(
              'The screen comes on again above $lux lux. Turn the light off and on and look at "Light now" to pick '
              'the level.',
              style: TextStyle(color: dimText, fontSize: 11),
            ),
            if (on && !darkOff.allowed) ...[
              const SizedBox(height: 10),
              Pill(
                selected: true,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                onTap: darkOffAsk,
                child: const Text('Allow HUD to lock the screen', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
            ],
          ],
        ],
      ),
    );
  }

  /// Heat guard and charge reminder (data/battery_care.dart), and what they did lately.
  Widget _batteryCard(Link link, Hud hud) {
    final c = batteryCare;
    Future<void> set(Map<String, Object> change) async {
      final next = <String, Object>{
        'heat': c.heatOn, 'warnC': c.warnC, 'offC': c.offC,
        'reminder': c.reminderOn, 'unplugAt': c.unplugAt, 'plugAt': c.plugAt,
        ...change,
      };
      if (await hud.layout.setPhoneOption('battery', next)) link.syncLayout();
    }

    String when(DateTime t) =>
        '${t.day}/${t.month} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final warnChoices = {36, 38, 40, 42, c.warnC}.toList()..sort();
    final offChoices = {43, 45, 48, c.offC}.where((v) => v > c.warnC).toList()..sort();
    final unplugChoices = {70, 80, 90, c.unplugAt}.toList()..sort();
    final plugChoices = {30, 40, 50, c.plugAt}.toList()..sort();
    return ListenableBuilder(
      listenable: Listenable.merge([batteryCare, phoneStatus]),
      builder: (context, _) => _Card(
        title: 'Battery care',
        children: [
          _info('Battery now',
              '${phoneStatus.percent < 0 ? '…' : '${phoneStatus.percent} %'}'
              '${phoneStatus.tempC == null ? '' : ' · ${phoneStatus.tempC!.toStringAsFixed(1)} °C'}'
              '${phoneStatus.charging ? ' · charging' : ''}',
              mono: true),
          const SizedBox(height: 6),
          Row(children: [
            const Expanded(child: Text('Heat guard', style: TextStyle(fontWeight: FontWeight.w600))),
            Segmented<bool>(
              size: 12,
              items: const [(true, 'On', Colors.white), (false, 'Off', Colors.white)],
              value: c.heatOn,
              onChanged: (v) async {
                await set({'heat': v});
                if (v && !darkOff.allowed) await darkOffAsk();
              },
            ),
          ]),
          if (c.heatOn) ...[
            const SizedBox(height: 8),
            const _Caption('Dim the screen at'),
            Segmented<int>(
              size: 12,
              items: [for (final v in warnChoices) (v, '$v °C', Colors.white)],
              value: c.warnC,
              onChanged: (v) => set({'warnC': v, if (c.offC <= v) 'offC': v + 5}),
            ),
            const SizedBox(height: 10),
            const _Caption('Turn the screen off at'),
            Segmented<int>(
              size: 12,
              items: [for (final v in offChoices) (v, '$v °C', Colors.white)],
              value: c.offC,
              onChanged: (v) => set({'offC': v}),
            ),
            const SizedBox(height: 6),
            Text('It comes back by itself at ${c.warnC - 2} °C. Turning the screen off needs the lock permission.',
                style: TextStyle(color: dimText, fontSize: 11)),
            if (!darkOff.allowed) ...[
              const SizedBox(height: 8),
              Pill(
                selected: true,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                onTap: darkOffAsk,
                child: const Text('Allow HUD to lock the screen', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
            ],
          ],
          const SizedBox(height: 12),
          Row(children: [
            const Expanded(child: Text('Charge reminder', style: TextStyle(fontWeight: FontWeight.w600))),
            Segmented<bool>(
              size: 12,
              items: const [(true, 'On', Colors.white), (false, 'Off', Colors.white)],
              value: c.reminderOn,
              onChanged: (v) => set({'reminder': v}),
            ),
          ]),
          if (c.reminderOn) ...[
            const SizedBox(height: 8),
            const _Caption('Unplug at'),
            Segmented<int>(
              size: 12,
              items: [for (final v in unplugChoices) (v, '$v %', Colors.white)],
              value: c.unplugAt,
              onChanged: (v) => set({'unplugAt': v}),
            ),
            const SizedBox(height: 10),
            const _Caption('Plug in at'),
            Segmented<int>(
              size: 12,
              items: [for (final v in plugChoices.where((v) => v < c.unplugAt)) (v, '$v %', Colors.white)],
              value: c.plugAt,
              onChanged: (v) => set({'plugAt': v}),
            ),
            const SizedBox(height: 6),
            Text('HUD can only remind you: Android does not let an app stop the charger.',
                style: TextStyle(color: dimText, fontSize: 11)),
          ],
          if (c.events.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(children: [
              const Expanded(child: _Caption('Recent events')),
              GestureDetector(
                onTap: batteryCare.clearEvents,
                child: Text('Clear', style: TextStyle(color: dimText, fontSize: 11)),
              ),
            ]),
            for (final e in c.events.take(8))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('${when(e.time)}  ${e.title}\n${e.detail}',
                    style: monoStyle.copyWith(fontSize: 10, color: dimText)),
              ),
          ],
        ],
      ),
    );
  }

  Widget _computers(Link link, Hud hud) => _Card(
    title: 'Computers',
    trailing: link.paired.isEmpty
        ? null
        : Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: const Color(0x2634D399), borderRadius: BorderRadius.circular(10)),
            child: Text(
              '${link.paired.length} paired',
              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: okColor),
            ),
          ),
    children: [
      for (final m in link.paired.values)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Dot(link.via(m.id) != null ? okColor : dimText, size: 7),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      m.name,
                      style: TextStyle(fontWeight: m.id == link.machineId ? FontWeight.w600 : FontWeight.w500),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Check code ${checkCode(m.fingerprint)}'
                      '${link.via(m.id) == null ? ' · off' : ' · ${link.via(m.id)}'}',
                      style: monoStyle.copyWith(fontSize: 10, color: dimText),
                    ),
                  ],
                ),
              ),
              if (m.id == link.machineId)
                const Padding(
                  padding: EdgeInsets.only(right: 4),
                  child: Icon(Icons.check_rounded, size: 18, color: memColor),
                ),
              IconButton(
                tooltip: 'Forget',
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                color: dimText,
                icon: const Icon(Icons.link_off_rounded),
                onPressed: () => _forget(link, m),
              ),
            ],
          ),
        ),
      if (link.paired.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 6),
          child: Text('None paired yet.', style: TextStyle(color: dimText)),
        ),
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: Pill(
          selected: true,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PairPage())),
          child: const Text('Pair a computer', style: TextStyle(fontWeight: FontWeight.w600)),
        ),
      ),
    ],
  );

  Widget _display(Link link, Hud hud) => _Card(
    title: 'Display',
    children: [
      const _Caption('Theme'),
      ListenableBuilder(
        listenable: hud.layout,
        builder: (context, _) => Segmented<String>(
          size: 12,
          items: [for (final e in hudThemes.entries) (e.key, e.value.label, e.value.accent)],
          value: '${hud.layout.phoneOptions['theme'] ?? 'aurora'}',
          onChanged: (v) async {
            if (await hud.layout.setPhoneOption('theme', v)) link.syncLayout();
          },
        ),
      ),
      const SizedBox(height: 12),
      const _Caption('Rotation'),
      Segmented<String>(
        size: 12,
        items: [for (final e in rotationChoices.entries) (e.key, e.value, Colors.white)],
        value: link.rotation,
        onChanged: link.setRotation,
      ),
      const SizedBox(height: 12),
      const _Caption('Now Playing, Gaming and Voice'),
      ListenableBuilder(
        listenable: homeMode,
        builder: (context, _) => Segmented<bool>(
          size: 12,
          items: const [(true, 'By itself', Colors.white), (false, 'Only when I tap', Colors.white)],
          value: homeMode.automatic,
          onChanged: homeMode.setAutomatic,
        ),
      ),
      const SizedBox(height: 6),
      const Text(
        'Home switches to Gaming while a game is in front on the computer, to Voice while you are in a Discord '
        'voice channel, to the big player while music plays, and back to the full clock after.',
        style: TextStyle(color: dimText, fontSize: 11),
      ),
    ],
  );

  Widget _connection(Link link, Hud hud) => _Card(
    title: 'Connection',
    trailing: Dot(link.online ? okColor : (link.state == LinkState.connecting ? upColor : dimText), size: 7),
    children: [
      _info('State', switch ((link.problem, link.state)) {
        (LinkProblem.notPaired, _) => 'Not paired',
        (LinkProblem.identityChanged, _) => 'Identity changed: pair again',
        (_, LinkState.online) => 'Connected${link.viaUsb ? ' by USB' : ' by Wi-Fi'}',
        (_, LinkState.connecting) => 'Connecting…',
        (_, LinkState.offline) => 'Not connected',
      }),
      _info('Computer', link.machineId == null ? '—' : hud.layout.machineName(link.machineId)),
      _info('App', Link.appVersion, mono: true),
      // Updates (data/app_update.dart): checked once a day; the dialog downloads, checks and opens Android's install.
      Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                switch (appUpdate) {
                  AppUpdate(status: UpdateStatus.checking) => 'Checking for updates…',
                  AppUpdate(available: true) => 'HUD ${appUpdate.latest!.version} is available',
                  AppUpdate(status: UpdateStatus.error) => "Couldn't check: ${appUpdate.error}",
                  AppUpdate(latest: null) => 'Updates not checked yet',
                  _ => 'The app is up to date',
                },
                style: TextStyle(color: appUpdate.available ? okColor : dimText, fontSize: 12),
              ),
            ),
            TextButton(
              onPressed: appUpdate.status == UpdateStatus.checking
                  ? null
                  : appUpdate.available
                  ? () => showUpdate(context)
                  : appUpdate.check,
              child: Text(appUpdate.available ? 'Update' : 'Check now'),
            ),
          ],
        ),
      ),
      _info('HUD on computer', link.agentVersion ?? '—', mono: true),
      if (link.agentOld)
        const Padding(
          padding: EdgeInsets.only(top: 4, bottom: 4),
          child: Text(
            'HUD on this computer is older than the app: update it there (Settings page or tray).',
            style: TextStyle(color: warnColor, fontSize: 12),
          ),
        ),
      if (link.lastError != null && !link.online) _info('Last problem', link.lastError!),
      _info('Screens revision', '${hud.layout.shared?['revision'] ?? '—'}', mono: true),
    ],
  );

  Widget _advancedCard(Link link) => _Card(
    title: 'Advanced',
    trailing: GestureDetector(
      onTap: () => setState(() => _advanced = !_advanced),
      child: Icon(_advanced ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 20, color: dimText),
    ),
    onTap: _advanced ? null : () => setState(() => _advanced = true),
    children: [
      if (!_advanced)
        const Text(
          'Computer address, for networks that block discovery',
          style: TextStyle(color: dimText, fontSize: 12),
        )
      else ...[
        const _Caption('Computer address'),
        Row(
          children: [
            Expanded(
              child: Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: const Color(0x0FFFFFFF),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: glassBorder),
                ),
                child: TextField(
                  controller: _address,
                  cursorColor: memColor,
                  style: monoStyle.copyWith(fontSize: 13, color: Colors.white),
                  decoration: const InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    hintText: '192.168.1.20:47801',
                    hintStyle: TextStyle(color: dimText),
                    contentPadding: EdgeInsets.symmetric(vertical: 10),
                  ),
                  keyboardType: TextInputType.url,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Pill(
              selected: true,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              onTap: () {
                FocusScope.of(context).unfocus();
                link.setManualAddress(_address.text);
              },
              child: const Text('Use', style: TextStyle(fontWeight: FontWeight.w600)),
            ),
          ],
        ),
        const SizedBox(height: 6),
        const Text(
          'Only if the computer isn\'t found by itself (some routers block discovery). The USB cable and the '
          'last address are always tried first.',
          style: TextStyle(color: dimText, fontSize: 11),
        ),
      ],
    ],
  );

  Widget _info(String k, String v, {bool mono = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 130,
          child: Text(k, style: const TextStyle(color: dimText, fontSize: 12)),
        ),
        Expanded(child: Text(v, style: mono ? monoStyle.copyWith(fontSize: 12) : const TextStyle(fontSize: 13))),
      ],
    ),
  );
}

/// A settings card: the mockup's glass box with a title line.
class _Card extends StatelessWidget {
  const _Card({required this.title, required this.children, this.trailing, this.onTap});
  final String title;
  final List<Widget> children;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Tile(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    ),
  );
}

class _Caption extends StatelessWidget {
  const _Caption(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      text.toUpperCase(),
      style: const TextStyle(fontSize: 10, color: dimText, fontWeight: FontWeight.w600, letterSpacing: 1),
    ),
  );
}
