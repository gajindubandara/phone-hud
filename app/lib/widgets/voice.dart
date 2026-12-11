// Home's Discord voice view (data/home_mode.dart, the user's mockup of 2026-12-11): the server and channel with the
// connection's ping, a card per person (initials in a coloured circle, a green ring and border while they talk,
// a red ✕ when muted; their Discord picture over the initials once it has loaded) and Mute / Deafen / Disconnect. After a disconnect it offers Reconnect for a minute.
// The data is the agent's `discord` topic (AGENT §2.8).

import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../connection/link.dart';
import 'common.dart';

const _indigo = Color(0xFF818CF8);
const _indigoSoft = Color(0xFFA5B4FC);
const _rose = Color(0xFFF43F5E);

/// Colour pairs for the initials circles, picked from the person's id (so a person keeps their colour).
const _gradients = [
  [Color(0xFF34D399), Color(0xFF06B6D4)], // emerald → cyan
  [Color(0xFF6366F1), Color(0xFFA855F7)], // indigo → purple
  [Color(0xFFFBBF24), Color(0xFFF43F5E)], // amber → rose
  [Color(0xFF38BDF8), Color(0xFF2563EB)], // sky → blue
  [Color(0xFFF472B6), Color(0xFFD946EF)], // pink → fuchsia
  [Color(0xFFA3E635), Color(0xFF10B981)], // lime → emerald
];

/// Mute, deafen, leave or rejoin, on the computer's Discord.
Future<void> discordAction(Link link, String action, [bool? on]) async {
  final c = link.client;
  if (c == null) return;
  try {
    await c.postJson('/api/discord/$action', on == null ? {} : {'on': on});
  } catch (_) {
    // The next voice event shows the real state.
  }
}

class VoiceCard extends StatelessWidget {
  const VoiceCard({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Hud.of(context).topics['discord'];
    return ListenableBuilder(
      listenable: t,
      builder: (context, _) {
        final v = t.value;
        final inVoice = v['state'] == 'voice';
        final people = [
          for (final p in (v['people'] is List ? v['people'] as List : const []))
            if (p is Map) p.cast<String, dynamic>(),
        ];
        return LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth > box.maxHeight * 1.4;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Header(v),
                const SizedBox(height: 8),
                Expanded(child: inVoice ? _People(people, wide) : _Left(v)),
                const SizedBox(height: 8),
                _Dock(v),
              ],
            );
          },
        );
      },
    );
  }
}

/// "🔊 Squad Lobby • #general-vc            ● Voice Connected • 18 ms"
class _Header extends StatelessWidget {
  const _Header(this.v);
  final Map<String, dynamic> v;

  @override
  Widget build(BuildContext context) {
    final inVoice = v['state'] == 'voice';
    final link = '${v['link'] ?? ''}';
    final ping = v['ping'];
    final (Color color, String status) = !inVoice
        ? (warnColor, 'Disconnected')
        : link == 'VOICE_CONNECTED' || link.isEmpty
        ? (okColor, ping is num ? 'Voice Connected • ${ping.round()} ms' : 'Voice Connected')
        : link == 'NO_ROUTE' || link == 'DISCONNECTED'
        ? (warnColor, 'No route')
        : (upColor, 'Connecting…');
    final guild = '${v['guild'] ?? ''}';
    final channel = '${v['channel'] ?? ''}';
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Color(0x1A6366F1),
        borderRadius: BorderRadius.all(Radius.circular(12)),
        border: Border.fromBorderSide(BorderSide(color: Color(0x33818CF8))),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          children: [
            const Icon(Icons.volume_up_rounded, size: 17, color: _indigo),
            const SizedBox(width: 8),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    if (guild.isNotEmpty) ...[
                      TextSpan(
                        text: guild,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const TextSpan(text: '  •  ', style: TextStyle(color: dimText)),
                    ],
                    TextSpan(
                      text: channel.isEmpty ? 'Voice' : '#$channel',
                      style: monoStyle.copyWith(color: _indigoSoft, fontSize: 13),
                    ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 14),
              ),
            ),
            const SizedBox(width: 8),
            Dot(color, size: 6),
            const SizedBox(width: 6),
            Text(status, style: monoStyle.copyWith(color: color, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

/// The people in the channel: a grid of cards, you first.
class _People extends StatelessWidget {
  const _People(this.people, this.wide);
  final List<Map<String, dynamic>> people;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final n = people.length;
    if (n == 0) {
      return const Center(
        child: Text('Nobody here yet', style: TextStyle(color: dimText, fontSize: 15)),
      );
    }
    final cols = wide ? (n <= 4 ? 4 : (n <= 10 ? 5 : 7)) : (n <= 4 ? 2 : (n <= 9 ? 3 : 4));
    final rows = (n / cols).ceil();
    return LayoutBuilder(
      builder: (context, box) {
        final h = (box.maxHeight - 8 * (rows - 1)) / rows;
        return Column(
          children: [
            for (var r = 0; r < rows; r++) ...[
              if (r > 0) const SizedBox(height: 8),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var c = 0; c < cols; c++) ...[
                      if (c > 0) const SizedBox(width: 8),
                      Expanded(
                        child: r * cols + c < n ? _Person(people[r * cols + c], h) : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _Person extends StatelessWidget {
  const _Person(this.p, this.height);
  final Map<String, dynamic> p;
  final double height;

  static String initials(String name) {
    final words = name.trim().split(RegExp(r'[\s_.\-]+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '?';
    if (words.length == 1) return words[0].characters.take(2).toString().toUpperCase();
    return (words[0].characters.first + words[1].characters.first).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final name = '${p['name'] ?? '?'}';
    final me = p['me'] == true;
    final deaf = p['deaf'] == true;
    final mute = deaf || p['mute'] == true;
    final speaking = !mute && p['speaking'] == true;
    final id = '${p['id'] ?? name}';
    final g = _gradients[id.codeUnits.fold<int>(0, (a, b) => (a * 31 + b) & 0x7fffffff) % _gradients.length];
    final tall = height >= 96;
    final size = (height * (tall ? 0.42 : 0.6)).clamp(26.0, 48.0);
    final avatar = SizedBox.square(
      dimension: size + 6,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: speaking ? okColor : Colors.transparent, width: 2.5),
              ),
            ),
          ),
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: g),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Center(
                      child: Text(
                        initials(name),
                        style: TextStyle(fontSize: size * 0.34, fontWeight: FontWeight.w700, color: Colors.white),
                      ),
                    ),
                    if (p['avatar'] is String) _Picture(id, p['avatar'] as String, size),
                  ],
                ),
              ),
            ),
          ),
          if (mute)
            Positioned(
              right: -1,
              bottom: -1,
              child: Container(
                width: 17,
                height: 17,
                decoration: BoxDecoration(
                  color: _rose,
                  shape: BoxShape.circle,
                  border: Border.all(color: bgColor, width: 2),
                ),
                child: Icon(deaf ? Icons.headset_off_rounded : Icons.close_rounded, size: 10, color: Colors.white),
              ),
            ),
        ],
      ),
    );
    final label = Text(
      me ? '$name (You)' : name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: tall ? TextAlign.center : TextAlign.start,
      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xE6FFFFFF)),
    );
    final badge = deaf
        ? _badge('Deafened', warnColor)
        : mute
        ? _badge('Muted', warnColor)
        : speaking
        ? _badge('Speaking', okColor)
        : null;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: glassFill,
        borderRadius: tileRadius,
        border: Border.all(color: speaking ? const Color(0x6634D399) : glassBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: tall
            ? Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  avatar,
                  const SizedBox(height: 6),
                  label,
                  if (badge != null) ...[const SizedBox(height: 4), badge] else const SizedBox(height: 19),
                ],
              )
            : Row(
                children: [
                  avatar,
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [label, if (badge != null && height >= 56) ...[const SizedBox(height: 3), badge]],
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  static Widget _badge(String text, Color color) => DecoratedBox(
    decoration: BoxDecoration(color: color.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(5)),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color),
      ),
    ),
  );
}

/// Pictures already loaded (a call's worth) and the ones that failed (not asked again).
final _pictures = <String, Uint8List>{};
final _pictureFailed = <String>{};
final _pictureLoading = <String>{};

/// A person's Discord picture, through the computer (GET /api/discord/avatar); nothing while it loads.
class _Picture extends StatefulWidget {
  const _Picture(this.user, this.hash, this.size);
  final String user, hash;
  final double size;

  @override
  State<_Picture> createState() => _PictureState();
}

class _PictureState extends State<_Picture> {
  String get _key => '${widget.user}/${widget.hash}';

  @override
  Widget build(BuildContext context) {
    final bytes = _pictures[_key];
    if (bytes == null) {
      if (!_pictureFailed.contains(_key)) _load();
      return const SizedBox.shrink();
    }
    final px = (widget.size * MediaQuery.devicePixelRatioOf(context)).round();
    return ClipOval(
      child: Image.memory(bytes, fit: BoxFit.cover, cacheWidth: px, gaplessPlayback: true),
    );
  }

  Future<void> _load() async {
    final key = _key;
    if (_pictureLoading.contains(key)) return;
    final c = Hud.of(context).link.client;
    if (c == null) return;
    _pictureLoading.add(key);
    try {
      final b = await c.getBytes(
        '/api/discord/avatar?user=${Uri.encodeQueryComponent(widget.user)}&hash=${Uri.encodeQueryComponent(widget.hash)}',
      );
      if (b == null) {
        _pictureFailed.add(key);
      } else {
        _pictures[key] = b;
        while (_pictures.length > 30) {
          _pictures.remove(_pictures.keys.first);
        }
      }
      if (mounted) setState(() {});
    } catch (_) {
      _pictureFailed.add(key);
    } finally {
      _pictureLoading.remove(key);
    }
  }
}

/// After leaving: "Disconnected from #general-vc".
class _Left extends StatelessWidget {
  const _Left(this.v);
  final Map<String, dynamic> v;

  @override
  Widget build(BuildContext context) {
    final channel = '${v['channel'] ?? ''}';
    final guild = '${v['guild'] ?? ''}';
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.phone_disabled_rounded, color: dimText, size: 26),
          const SizedBox(height: 8),
          Text(
            channel.isEmpty ? 'Not in a voice channel' : 'Disconnected from #$channel',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: softText),
          ),
          if (v['rejoin'] == true) ...[
            const SizedBox(height: 4),
            Text(
              guild.isEmpty ? 'Tap Reconnect to go back.' : 'Tap Reconnect to go back to $guild.',
              style: const TextStyle(fontSize: 13, color: dimText),
            ),
          ],
        ],
      ),
    );
  }
}

/// Mute · Deafen · Disconnect (or Reconnect). Disconnect asks for a second tap, so a stray touch doesn't drop you.
class _Dock extends StatefulWidget {
  const _Dock(this.v);
  final Map<String, dynamic> v;

  @override
  State<_Dock> createState() => _DockState();
}

class _DockState extends State<_Dock> {
  Timer? _confirm;

  @override
  void dispose() {
    _confirm?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final link = Hud.of(context).link;
    final v = widget.v;
    final inVoice = v['state'] == 'voice';
    final deaf = v['deaf'] == true;
    final mute = deaf || v['mute'] == true;
    final armed = _confirm != null;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _Button(
          icon: mute ? Icons.mic_off_rounded : Icons.mic_rounded,
          label: mute ? 'Unmute' : 'Mute',
          on: mute,
          onTap: () async {
            if (deaf) await discordAction(link, 'deaf', false); // like Discord: unmuting also undeafens
            await discordAction(link, 'mute', !mute);
          },
        ),
        const SizedBox(width: 10),
        _Button(
          icon: deaf ? Icons.headset_off_rounded : Icons.headset_rounded,
          label: deaf ? 'Undeafen' : 'Deafen',
          on: deaf,
          onTap: () => discordAction(link, 'deaf', !deaf),
        ),
        const SizedBox(width: 10),
        if (inVoice)
          _Button(
            icon: Icons.call_end_rounded,
            label: armed ? 'Tap to leave' : 'Disconnect',
            fill: _rose.withValues(alpha: armed ? 1 : 0.85),
            onTap: () {
              if (armed) {
                _confirm?.cancel();
                setState(() => _confirm = null);
                discordAction(link, 'leave');
              } else {
                setState(
                  () => _confirm = Timer(const Duration(seconds: 3), () {
                    if (mounted) setState(() => _confirm = null);
                  }),
                );
              }
            },
          )
        else if (v['rejoin'] == true)
          _Button(
            icon: Icons.call_rounded,
            label: 'Reconnect',
            fill: okColor,
            dark: true,
            onTap: () => discordAction(link, 'rejoin'),
          ),
      ],
    );
  }
}

class _Button extends StatelessWidget {
  const _Button({
    required this.icon,
    required this.label,
    required this.onTap,
    this.on = false,
    this.fill,
    this.dark = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool on; // muted / deafened: a red tint
  final Color? fill; // Disconnect / Reconnect
  final bool dark; // black text on a light fill

  @override
  Widget build(BuildContext context) {
    final fg = dark ? Colors.black : (on ? const Color(0xFFFECDD3) : Colors.white);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: fill ?? (on ? const Color(0x40F43F5E) : const Color(0x12FFFFFF)),
          borderRadius: const BorderRadius.all(Radius.circular(999)),
          border: fill != null
              ? null
              : Border.all(color: on ? const Color(0x66FB7185) : glassBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: fg),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: fg),
            ),
          ],
        ),
      ),
    );
  }
}
