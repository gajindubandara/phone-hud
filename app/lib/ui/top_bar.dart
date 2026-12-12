// The top bar of a screen (its "Top bar" box in the editor), in the user's mockup style: pills for the weather, the
// Full Clock / Now Playing mode (on screens with a clock), the selected computer (tap: pick another), the phone's battery and a settings button.

import 'package:material_ui/material_ui.dart';

import '../connection/link.dart';
import '../data/app_update.dart';
import '../data/battery_care.dart';
import '../data/home_mode.dart';
import '../data/phone_status.dart';
import '../data/topics.dart';
import '../data/weather.dart';
import '../widgets/common.dart';
import '../widgets/weather_tile.dart' show weatherIcon;
import 'pair_page.dart';
import 'settings_page.dart';
import 'update_dialog.dart';

class TopBar extends StatelessWidget {
  const TopBar({super.key, required this.hasClock, this.title = ''});
  final bool hasClock; // the mode pill only makes sense next to a clock
  final String title; // the screen's name, for the monitor header of screens without a clock

  @override
  Widget build(BuildContext context) {
    final hud = Hud.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 560; // landscape: longer labels
        return ListenableBuilder(
          listenable: Listenable.merge([hud.link, hud.weather, hud.layout, phoneStatus, homeMode, appUpdate]),
          // Landscape: weather on the left, the mode toggle near the middle, computer / battery / settings on the right
          // (2 : 3 of what is left); long names are cut short. Portrait: everything side by side (_narrow).
          builder: (context, _) => !hasClock
              ? _monitor(context, hud, wide)
              : !wide
              ? _narrow(context, hud)
              : Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: _WeatherPill(hud.weather, wide: wide),
                      ),
                    ),
                    if (hasClock && homeMode.choices.length > 1) ...[
                      const SizedBox(width: 6),
                      _ModePill(hud.link, wide: wide),
                      const SizedBox(width: 6),
                    ],
                    // The right side holds more (computer, battery, Update, settings), so it gets more room.
                    Expanded(
                      flex: 3,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          ..._computers(context, hud, wide),
                          if (phoneStatus.percent >= 0) ...[const SizedBox(width: 6), _BatteryPill(wide: wide)],
                          if (appUpdate.offered) ...[const SizedBox(width: 6), UpdatePill(wide: wide)],
                          const SizedBox(width: 6),
                          Pill(
                            padding: const EdgeInsets.all(6),
                            onTap: () =>
                                Navigator.of(context)
                                    .push(MaterialPageRoute<void>(builder: (_) => const SettingsPage())),
                            child: const Icon(Icons.settings_outlined, size: 16),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
        );
      },
    );
  }

  /// Portrait (about 350 dp): no room to keep the toggle centred, so the pills sit side by side at their smallest:
  /// the weather as icon and temperature, the computer without its arrow; only the computer's name gives way.
  Widget _narrow(BuildContext context, Hud hud) {
    const gap = SizedBox(width: 4);
    return Row(
      children: [
        _WeatherPill(hud.weather, wide: false, compact: true),
        if (homeMode.choices.length > 1) ...[gap, _ModePill(hud.link, wide: false)],
        gap,
        ..._computers(context, hud, false, compact: true),
        if (phoneStatus.percent >= 0) ...[gap, const _BatteryPill(wide: false)],
        if (appUpdate.offered) ...[gap, const UpdatePill(wide: false)],
        gap,
        Pill(
          padding: const EdgeInsets.all(6),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SettingsPage())),
          child: const Icon(Icons.settings_outlined, size: 16),
        ),
      ],
    );
  }

  /// Screens without a clock (Processes, Resources): the mockup's monitor header, "● Laptop • Processes" on the
  /// left (tap: pick another computer), the battery and settings on the right.
  Widget _monitor(BuildContext context, Hud hud, bool wide) {
    final link = hud.link;
    final on = link.machinesOn;
    final name = link.problem == LinkProblem.notPaired ? 'No computer' : hud.layout.machineName(link.machineId);
    final color = switch ((link.problem, link.state)) {
      (LinkProblem.none, LinkState.online) => link.agentOld ? upColor : okColor,
      // Trying again happens quietly: it looks like offline until the computer answers.
      (LinkProblem.none, LinkState.connecting || LinkState.offline) => dimText,
      _ => warnColor,
    };
    return Row(
      children: [
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Pill(
                  onTap: link.problem == LinkProblem.none
                      ? () => showComputers(context)
                      : () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PairPage())),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Dot(color, size: 6),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          title.isEmpty ? name : '$name  •  $title',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600, letterSpacing: 0.3),
                        ),
                      ),
                      if (on.length >= 2) ...[const SizedBox(width: 7), _OnBadge(on.length)],
                      const SizedBox(width: 2),
                      const Icon(Icons.expand_more_rounded, size: 15, color: dimText),
                    ],
                  ),
                ),
              ),
              if (wide && link.online)
                Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: Text(
                    link.viaUsb ? 'USB' : 'Wi-Fi',
                    style: monoStyle.copyWith(fontSize: 11, color: const Color(0x66FFFFFF)),
                  ),
                ),
            ],
          ),
        ),
        if (phoneStatus.percent >= 0) ...[_BatteryPill(wide: wide), const SizedBox(width: 6)],
        if (appUpdate.offered) ...[UpdatePill(wide: wide), const SizedBox(width: 6)],
        Pill(
          padding: const EdgeInsets.all(6),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SettingsPage())),
          child: const Icon(Icons.settings_outlined, size: 16),
        ),
      ],
    );
  }

  /// The selected computer and its state. Tap: pick another paired computer (or pair, when there is a problem).
  /// With two or more on, a small "2 on" badge says there is a choice.
  List<Widget> _computers(BuildContext context, Hud hud, bool wide, {bool compact = false}) {
    final link = hud.link;
    final on = link.machinesOn;
    final (color, word) = switch ((link.problem, link.state)) {
      (LinkProblem.notPaired, _) => (warnColor, 'not paired'),
      (LinkProblem.identityChanged, _) => (warnColor, 'pair again'),
      (_, LinkState.online) => (link.agentOld ? upColor : okColor, link.agentOld ? 'update HUD' : null),
      (_, LinkState.connecting || LinkState.offline) => (dimText, 'offline'), // retries are quiet
    };
    final name = link.problem == LinkProblem.notPaired ? 'No computer' : hud.layout.machineName(link.machineId);
    return [
      Flexible(
        child: Pill(
          padding: EdgeInsets.symmetric(horizontal: compact ? 9 : 11, vertical: 6),
          onTap: link.problem == LinkProblem.none
              ? () => showComputers(context)
              : () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PairPage())),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.laptop_outlined, size: 15),
              const SizedBox(width: 6),
              Flexible(
                child: Text.rich(
                  TextSpan(
                    text: name,
                    children: [if (word != null && wide) TextSpan(text: ' · $word', style: TextStyle(color: color))],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 7),
              Dot(color, size: 6),
              if (on.length >= 2) ...[const SizedBox(width: 7), _OnBadge(on.length)],
              if (!compact) ...[
                const SizedBox(width: 2),
                const Icon(Icons.expand_more_rounded, size: 15, color: dimText),
              ],
            ],
          ),
        ),
      ),
    ];
  }
}

/// The computer picker: every paired computer, the ones that are on first; tap one that is on to show its data.
Future<void> showComputers(BuildContext context) {
  final hud = Hud.of(context);
  return showDialog<void>(
    context: context,
    barrierColor: const Color(0xB3000000),
    builder: (ctx) => Dialog(
      backgroundColor: const Color(0xFF0E1014),
      insetPadding: const EdgeInsets.all(24),
      shape: const RoundedRectangleBorder(
        borderRadius: tileRadius,
        side: BorderSide(color: glassBorder),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: ListenableBuilder(
          listenable: Listenable.merge([hud.link, hud.layout]),
          builder: (ctx, _) {
            final link = hud.link;
            final on = link.machinesOn;
            final ids = [...on, ...link.paired.keys.where((id) => !on.contains(id))];
            return ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 12),
              children: [
                const Padding(padding: EdgeInsets.fromLTRB(20, 4, 20, 10), child: CardTitle('Computers', memColor)),
                for (final id in ids) _ComputerRow(id, on: on.contains(id)),
                const Divider(color: glassBorder, height: 16),
                ListTile(
                  leading: const Icon(Icons.add_link_rounded, color: softText),
                  title: const Text('Pair a computer', style: TextStyle(color: softText)),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PairPage()));
                  },
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

class _ComputerRow extends StatelessWidget {
  const _ComputerRow(this.id, {required this.on});
  final String id;
  final bool on;

  @override
  Widget build(BuildContext context) {
    final hud = Hud.of(context);
    final link = hud.link;
    final selected = id == link.machineId;
    final via = link.via(id);
    final status = on ? (via ?? 'on') : 'off'; // retries are quiet, as in the top bar
    return ListTile(
      enabled: on || selected,
      leading: Icon(Icons.laptop_outlined, color: on ? Colors.white : dimText),
      title: Text(
        hud.layout.machines.containsKey(id) ? hud.layout.machineName(id) : (link.paired[id]?.name ?? 'Computer'),
        style: TextStyle(fontWeight: selected ? FontWeight.w600 : FontWeight.w500, color: on ? Colors.white : dimText),
      ),
      subtitle: Row(
        children: [
          Dot(on ? okColor : dimText, size: 6),
          const SizedBox(width: 6),
          Text(status, style: const TextStyle(color: dimText, fontSize: 12)),
        ],
      ),
      trailing: selected ? const Icon(Icons.check_rounded, color: memColor) : null,
      onTap: () {
        Navigator.of(context).pop();
        if (!selected) link.choose(id);
      },
    );
  }
}

/// "2 on": more than one computer can be picked.
class _OnBadge extends StatelessWidget {
  const _OnBadge(this.n);
  final int n;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
    decoration: BoxDecoration(
      color: const Color(0x2634D399),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: const Color(0x5934D399)),
    ),
    child: Text(
      '$n on',
      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: okColor),
    ),
  );
}

class _WeatherPill extends StatelessWidget {
  const _WeatherPill(this.w, {required this.wide, this.compact = false});
  final Weather w;
  final bool wide;
  final bool compact; // portrait: icon and temperature only

  @override
  Widget build(BuildContext context) {
    final d = w.data;
    if (!w.hasLocation || !w.ready || d == null) {
      return Pill(
        child: Text(
          compact ? '—' : w.hasLocation ? (w.place ?? 'Weather') : 'No city set',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: dimText),
        ),
      );
    }
    final cur = d['current'] as Map<String, dynamic>;
    final code = (cur['weather_code'] as num).toInt();
    final day = cur['is_day'] != 0;
    final temp = num0(cur['temperature_2m']).round();
    final place = !compact && w.place?.isNotEmpty == true;
    return Pill(
      padding: EdgeInsets.symmetric(horizontal: compact ? 9 : 11, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(weatherIcon(code, day: day), size: 15, color: day ? upColor : const Color(0xFF7DD3FC)),
          const SizedBox(width: 6),
          // The place and, in landscape, the sky; both cut short when space is tight.
          if (place || wide)
            Flexible(
              child: Text.rich(
                TextSpan(
                  children: [
                    if (place) TextSpan(text: w.place!, style: const TextStyle(color: Color(0xCCFFFFFF))),
                    if (wide)
                      TextSpan(
                        text: '${place ? '  ·  ' : ''}${weatherText(code)}',
                        style: const TextStyle(color: Color(0x80FFFFFF)),
                      ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          if (wide || place) const Text('  ·  ', style: TextStyle(color: Color(0x40FFFFFF))),
          Text(
            '$temp°',
            style: const TextStyle(fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()]),
          ),
          Text(
            w.imperial ? 'F' : 'C',
            style: const TextStyle(color: Color(0x99FFFFFF), fontWeight: FontWeight.w400),
          ),
        ],
      ),
    );
  }
}

/// Which Home view: Full Clock, Now Playing, Gaming, Voice (data/home_mode.dart); the active one white. Shown only
/// while there is something besides the clock. Two choices in landscape: the full names. More, or portrait: an icon
/// each, and in landscape the active one also gets a short name, so four still fit beside the other pills.
class _ModePill extends StatelessWidget {
  const _ModePill(this.link, {required this.wide});
  final Link link;
  final bool wide;

  static const _labels = {
    HomeView.clock: 'Full Clock',
    HomeView.music: 'Now Playing',
    HomeView.game: 'Gaming',
    HomeView.voice: 'Voice',
  };
  static const _short = {HomeView.clock: 'Clock', HomeView.music: 'Music', HomeView.game: 'Game', HomeView.voice: 'Voice'};
  static const _icons = {
    HomeView.clock: Icons.schedule_rounded,
    HomeView.music: Icons.music_note_rounded,
    HomeView.game: Icons.sports_esports_rounded,
    HomeView.voice: Icons.headset_mic_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final showing = homeMode.showing;
    final choices = homeMode.choices;
    final names = wide && choices.length <= 2;
    Widget seg(HomeView v) {
      final active = v == showing;
      final color = active ? Colors.black : const Color(0x99FFFFFF);
      final style = TextStyle(fontSize: 12, fontWeight: active ? FontWeight.w600 : FontWeight.w500, color: color);
      return Pill(
        selected: active,
        border: active ? null : Colors.transparent,
        padding: names
            ? const EdgeInsets.symmetric(horizontal: 10, vertical: 5)
            : active && wide
            ? const EdgeInsets.fromLTRB(7, 5, 9, 5)
            : EdgeInsets.all(wide ? 5 : 4),
        onTap: () => homeMode.set(v),
        child: names
            ? Text(_labels[v]!, style: style)
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(_icons[v], size: 15, color: color),
                  if (active && wide) ...[const SizedBox(width: 5), Text(_short[v]!, style: style)],
                ],
              ),
      );
    }

    return Pill(
      padding: const EdgeInsets.all(2),
      child: Row(mainAxisSize: MainAxisSize.min, children: [for (final v in choices) seg(v)]),
    );
  }
}

/// The phone's battery: green, red at 20 % or less; while charging always green with a bolt beside it. In landscape
/// the percentage too.
class _BatteryPill extends StatelessWidget {
  const _BatteryPill({required this.wide});
  final bool wide;

  static const low = 20;

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: batteryCare, builder: (_, _) => _pill());

  Widget _pill() {
    final p = phoneStatus.percent.clamp(0, 100);
    final charging = phoneStatus.charging;
    final color = charging || p > low ? okColor : warnColor;
    final hot = batteryCare.dim && phoneStatus.tempC != null;
    final remind = batteryCare.reminder;
    return Pill(
      padding: EdgeInsets.symmetric(horizontal: wide ? 11 : 8, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hot) ...[
            const Icon(Icons.thermostat_rounded, size: 14, color: warnColor),
            Text('${phoneStatus.tempC!.round()}°',
                style: const TextStyle(fontWeight: FontWeight.w600, color: warnColor, fontSize: 12)),
            const SizedBox(width: 6),
          ] else if (remind != null) ...[
            if (wide)
              Text(remind,
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12, color: remind == 'Unplug' ? memColor : warnColor))
            else
              Icon(remind == 'Unplug' ? Icons.power_off_rounded : Icons.power_rounded, size: 14,
                  color: remind == 'Unplug' ? memColor : warnColor),
            const SizedBox(width: 6),
          ],
          if (charging) ...[const Icon(Icons.bolt_rounded, size: 14, color: okColor), const SizedBox(width: 2)],
          if (wide) ...[
            Text(
              '$p%',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: p <= low && !charging ? warnColor : null,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 6),
          ],
          // The battery outline, filled to the level in its colour.
          Container(
            width: 20,
            height: 11,
            padding: const EdgeInsets.all(1.5),
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0x8CFFFFFF)),
              borderRadius: BorderRadius.circular(3),
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: (p / 100).clamp(0.1, 1.0), // a sliver even when nearly empty
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(1.5)),
                ),
              ),
            ),
          ),
          Container(
            width: 2,
            height: 5,
            margin: const EdgeInsets.only(left: 1),
            decoration: const BoxDecoration(
              color: Color(0x8CFFFFFF),
              borderRadius: BorderRadius.horizontal(right: Radius.circular(1)),
            ),
          ),
        ],
      ),
    );
  }
}
