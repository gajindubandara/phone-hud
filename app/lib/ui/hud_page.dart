// The main page: the screens in a PageView (only the one on display and its neighbours are built), dots that
// show briefly after a swipe, and a long press anywhere for the phone's settings.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../connection/link.dart';
import '../data/battery_care.dart';
import '../data/dark_off.dart';
import '../data/home_mode.dart';
import '../data/topics.dart';
import '../layout/layout_sync.dart';
import '../platform.dart';
import '../widgets/common.dart';
import 'pair_page.dart';
import 'screen_view.dart';
import 'settings_page.dart';

class HudPage extends StatefulWidget {
  const HudPage({super.key});

  @override
  State<HudPage> createState() => _HudPageState();
}

class _HudPageState extends State<HudPage> {
  final _pages = PageController();
  String? _currentId;
  bool _dots = false;
  Timer? _dotsTimer;
  Timer? _homeTimer;

  @override
  void initState() {
    super.initState();
    darkOff.lightWakes.addListener(_wokeByLight);
    batteryCare.addListener(_showEvents);
    WidgetsBinding.instance.addPostFrameCallback((_) => _showEvents());
  }

  bool _eventsOpen = false;

  /// What the battery care did while nobody was looking ("While you were away"); shown once, then marked seen.
  Future<void> _showEvents() async {
    final fresh = batteryCare.unseen;
    if (!mounted || _eventsOpen || fresh.isEmpty) return;
    _eventsOpen = true;
    String when(DateTime t) =>
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('While you were away'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final e in fresh.take(6))
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${when(e.time)}  ${e.title}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(e.detail, style: monoStyle.copyWith(fontSize: 11, color: dimText)),
                    ],
                  ),
                ),
              if (fresh.length > 6) Text('and ${fresh.length - 6} more (see Settings)', style: TextStyle(color: dimText)),
            ],
          ),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
      ),
    );
    batteryCare.markSeen();
    _eventsOpen = false;
  }

  /// Woken by the light (screen off in the dark): back to Home, the clock, from wherever HUD was left.
  void _wokeByLight() {
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    if (_pages.hasClients && (_pages.page ?? 0) != 0) _pages.jumpToPage(0);
  }

  @override
  void dispose() {
    darkOff.lightWakes.removeListener(_wokeByLight);
    batteryCare.removeListener(_showEvents);
    _dotsTimer?.cancel();
    _homeTimer?.cancel();
    _pages.dispose();
    super.dispose();
  }

  void _showDots() {
    if (!_dots) setState(() => _dots = true);
    _dotsTimer?.cancel();
    _dotsTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _dots = false);
    });
  }

  /// Back to the first screen after the layout's "home after" time without touches (0: off).
  void _touched() {
    darkOff.touched();
    _homeTimer?.cancel();
    final secs = (Hud.of(context).layout.phoneOptions['homeAfterSeconds'] as num?)?.toInt() ?? 0;
    if (secs <= 0) return;
    _homeTimer = Timer(Duration(seconds: secs), () {
      if (mounted && _pages.hasClients && (_pages.page ?? 0) != 0) _pages.jumpToPage(0);
    });
  }

  /// Double tap on Home (the first screen, nothing open on top): the screen goes off. The first time, Android asks for
  /// the one-time "lock the screen" permission.
  Future<void> _sleepNow() async {
    if (!mounted || (ModalRoute.of(context)?.isCurrent ?? false) == false) return;
    if (_pages.hasClients && (_pages.page ?? 0).round() != 0) return;
    if (!await darkOffAllowed()) return darkOffAsk();
    await sleepNow(darkOff.darkLux.toDouble());
  }

  void _openSettings() =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SettingsPage()));

  void _openPairing() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PairPage()));

  @override
  Widget build(BuildContext context) {
    final hud = Hud.of(context);
    return Scaffold(
      backgroundColor: bgColor,
      resizeToAvoidBottomInset: false, // the keyboard covers the screen instead of squeezing it
      body: Listener(
        onPointerDown: (_) => _touched(),
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onLongPress: _openSettings,
          onDoubleTap: _sleepNow,
          child: ListenableBuilder(
            listenable: Listenable.merge([hud.layout, hud.link, homeMode]),
            builder: (context, _) => _body(hud),
          ),
        ),
      ),
    );
  }

  Widget _body(Hud hud) {
    final screens = hud.layout.screensFor(hud.link.machineId);
    if (screens.isEmpty) return _waiting(hud);
    final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;

    var index = screens.indexWhere((s) => s['id'] == _currentId);
    if (index < 0) {
      index = _pages.hasClients ? (_pages.page?.round() ?? 0).clamp(0, screens.length - 1) : 0;
      _currentId = screens[index]['id'] as String?;
    }
    // The list changed under the page on display (a layout update): keep showing the same screen.
    if (_pages.hasClients && _pages.page?.round() != index) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_pages.hasClients) _pages.jumpToPage(index);
      });
    }
    hud.link.want(_topicsOf(hud, screens[index], landscape));

    return Stack(children: [
      PageView.builder(
        controller: _pages,
        allowImplicitScrolling: true, // the neighbours are built before a swipe reaches them
        itemCount: screens.length,
        onPageChanged: (i) {
          _currentId = screens[i]['id'] as String?;
          hud.link.want(_topicsOf(hud, screens[i], landscape));
          _showDots();
        },
        itemBuilder: (context, i) => ScreenView(
          key: ValueKey('${screens[i]['id']}-$landscape'),
          screen: screens[i],
          landscape: landscape,
        ),
      ),
      if (_dots && screens.length > 1)
        Positioned(
          left: 0,
          right: 0,
          bottom: 6,
          child: IgnorePointer(
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var i = 0; i < screens.length; i++)
                Container(
                  width: 7,
                  height: 7,
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i == index ? Colors.white : const Color(0xFF4A535C),
                  ),
                ),
            ]),
          ),
        ),
    ]);
  }

  Set<String> _topicsOf(Hud hud, Section screen, bool landscape) => {
        for (final (w, _) in placed(screen, landscape)) ...hud.registry.topicsOf('${w['type']}'),
        // A clock watches the music, games and Discord voice, to switch to Now Playing, Gaming or Voice
        // (data/home_mode.dart); Gaming
        // shows the computer's resources while it is on screen.
        if (placed(screen, landscape).any((e) => e.$1['type'] == 'clock')) ...[
          'media',
          'volume',
          if (hud.link.agentHasGame) 'game',
          if (hud.link.agentHasDiscord) 'discord',
          if (homeMode.showing == HomeView.game) ...['cpu', 'gpu', 'memory', 'network', 'temps'],
        ],
      };

  Widget _waiting(Hud hud) {
    final link = hud.link;
    final text = switch ((link.problem, link.state)) {
      (LinkProblem.notPaired, _) => 'Not paired with a computer yet.',
      (LinkProblem.identityChanged, _) => "${link.machine?.name ?? 'The computer'}'s identity changed: pair again.",
      (_, LinkState.connecting) => 'Connecting to ${link.machine?.name ?? 'the computer'}…',
      _ => 'Looking for ${link.machine?.name ?? 'the computer'}…\nIs HUD running on it?',
    };
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.desktop_windows_outlined, size: 48, color: dimText),
          const SizedBox(height: 16),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(color: softText, fontSize: 16)),
          const SizedBox(height: 16),
          if (link.problem != LinkProblem.none)
            FilledButton(onPressed: _openPairing, child: const Text('Pair with a computer')),
          TextButton(onPressed: _openSettings, child: const Text('Settings')),
        ]),
      ),
    );
  }
}
