// Music: what the computer is playing, with controls and volume (topics `media`, `volume`).
//
//   XS play/pause · S + title · M + artist, previous/next · L + album picture, progress · XL + volume, app name

import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../connection/link.dart';
import '../layout/size_class.dart';
import 'common.dart';

/// Album pictures by id (an id never changes its picture); the last few only.
final _art = <String, Uint8List>{};
final _artLoading = <String>{};

class MusicWidget extends StatelessWidget {
  const MusicWidget(this.cell, {super.key});
  final Cell cell;

  @override
  Widget build(BuildContext context) {
    return Tile(
      child: TopicView(
        topic: 'media',
        label: 'Music',
        builder: (context, m) {
          if (m['active'] != true) return const NoData(label: 'Nothing playing');
          return _Player(cell, m);
        },
      ),
    );
  }
}

class _Player extends StatelessWidget {
  const _Player(this.cell, this.m);
  final Cell cell;
  final Map<String, dynamic> m;

  @override
  Widget build(BuildContext context) {
    final link = Hud.of(context).link;
    final size = cell.size;
    final playing = m['playing'] == true;
    final can = (m['can'] as Map<String, dynamic>?) ?? const {};
    final title = (m['title'] as String?)?.trim().isNotEmpty == true ? m['title'] as String : 'Unknown';
    final artist = (m['artist'] as String?) ?? '';

    Widget button(IconData icon, String action, {bool enabled = true, double size = 32}) => IconButton(
      iconSize: size,
      padding: EdgeInsets.zero,
      constraints: BoxConstraints.tightFor(width: size + 12, height: size + 12),
      color: Colors.white,
      disabledColor: dimText,
      icon: Icon(icon),
      onPressed: enabled ? () => mediaAction(link, action) : null,
    );

    final playButton = button(
      playing ? Icons.pause_circle_filled : Icons.play_circle_filled,
      'toggle',
      enabled: playing ? can['pause'] != false : can['play'] != false,
      size: size == SizeClass.xs ? 40 : 44,
    );

    if (size == SizeClass.xs) return Center(child: FittedBox(child: playButton));
    if (size == SizeClass.s) {
      return Row(
        children: [
          Expanded(child: Label(title, color: Colors.white, size: 15)),
          FittedBox(child: playButton),
        ],
      );
    }

    final controls = FittedBox(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button(Icons.skip_previous, 'previous', enabled: can['previous'] != false),
          playButton,
          button(Icons.skip_next, 'next', enabled: can['next'] != false),
        ],
      ),
    );
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Label(title, color: Colors.white, size: size >= SizeClass.l ? 18 : 15),
        if (artist.isNotEmpty) Label(artist, size: 13),
        if (size == SizeClass.xl && cell.settings['showApp'] != false && m['app'] != null)
          Label('${m['app']}', color: dimText, size: 11),
      ],
    );

    if (size == SizeClass.m) {
      return Column(
        children: [
          Expanded(child: text),
          Expanded(child: Center(child: controls)),
        ],
      );
    }

    final showArt = cell.settings['showArt'] != false;
    final dur = m['duration'];
    final pos = m['position'];
    return Column(
      children: [
        Expanded(
          flex: 3,
          child: Row(
            children: [
              if (showArt) ...[
                AspectRatio(aspectRatio: 1, child: AlbumArt(m['artId'] as String?)),
                const SizedBox(width: 10),
              ],
              Expanded(child: text),
            ],
          ),
        ),
        if (dur is num && dur > 0 && pos is num) ...[
          const SizedBox(height: 6),
          Bar(pos / dur, color: Colors.white, height: 4),
          Row(
            children: [
              Label(duration(pos), color: dimText, size: 11),
              const Spacer(),
              Label(duration(dur), color: dimText, size: 11),
            ],
          ),
        ],
        Expanded(flex: 2, child: Center(child: controls)),
        if (size == SizeClass.xl && cell.settings['showVolume'] != false) const VolumeControl(),
      ],
    );
  }
}

/// Play/pause (`toggle`), `previous` or `next` on the computer.
Future<void> mediaAction(Link link, String action) async {
  final c = link.client;
  if (c == null) return;
  try {
    await c.postJson('/api/media/$action', {});
  } catch (_) {
    // The next media event shows the real state.
  }
}

class AlbumArt extends StatefulWidget {
  const AlbumArt(this.id, {super.key});
  final String? id;

  @override
  State<AlbumArt> createState() => _AlbumArtState();
}

class _AlbumArtState extends State<AlbumArt> {
  @override
  Widget build(BuildContext context) {
    final id = widget.id;
    final bytes = id == null ? null : _art[id];
    if (id != null && bytes == null) _load(id);
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: bytes == null
          ? const DecoratedBox(
              // The mockup's placeholder: an indigo → purple → emerald gradient.
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF6366F1), Color(0xFFA855F7), Color(0xFF34D399)],
                ),
              ),
              child: Center(child: Icon(Icons.music_note, color: Colors.white70)),
            )
          : LayoutBuilder(
              builder: (context, box) {
                final px = (box.maxWidth * MediaQuery.devicePixelRatioOf(context)).round();
                return Image.memory(bytes, fit: BoxFit.cover, cacheWidth: px, gaplessPlayback: true);
              },
            ),
    );
  }

  Future<void> _load(String id) async {
    if (_artLoading.contains(id)) return;
    final c = Hud.of(context).link.client;
    if (c == null) return;
    _artLoading.add(id);
    try {
      final b = await c.getBytes('/api/media/art?id=${Uri.encodeQueryComponent(id)}');
      if (b != null) {
        _art[id] = b;
        while (_art.length > 4) {
          _art.remove(_art.keys.first);
        }
        if (mounted) setState(() {});
      }
    } catch (_) {
    } finally {
      _artLoading.remove(id);
    }
  }
}

/// The computer's volume: mute button and slider (topic `volume`). [compact]: a small icon and a short thin slider,
/// for Home's Now Playing bar.
class VolumeControl extends StatefulWidget {
  const VolumeControl({super.key, this.compact = false});
  final bool compact;

  @override
  State<VolumeControl> createState() => _VolumeControlState();
}

class _VolumeControlState extends State<VolumeControl> {
  double? _drag; // while the finger is on the slider
  Timer? _send;
  DateTime _last = DateTime(0);

  void _post(Link link, Map<String, Object> body) {
    final c = link.client;
    if (c != null) c.postJson('/api/volume', body).catchError((_) => (0, <String, dynamic>{}));
  }

  @override
  void dispose() {
    _send?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final link = Hud.of(context).link;
    return TopicView(
      topic: 'volume',
      builder: (context, v) {
        final muted = v['muted'] == true;
        final level = _drag ?? num0(v['level']);
        final compact = widget.compact;
        final slider = SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: compact ? 3 : 4,
            activeTrackColor: Colors.white,
            inactiveTrackColor: const Color(0x29FFFFFF),
            thumbColor: Colors.white,
            overlayShape: SliderComponentShape.noOverlay,
            thumbShape: RoundSliderThumbShape(enabledThumbRadius: compact ? 5 : 7),
          ),
          child: Slider(
            value: level.clamp(0, 100),
            max: 100,
            onChanged: (x) {
              setState(() => _drag = x);
              // At most ~6 changes a second while dragging, then the final value.
              final now = DateTime.now();
              if (now.difference(_last).inMilliseconds > 150) {
                _last = now;
                _post(link, {'level': x.round()});
              }
            },
            onChangeEnd: (x) {
              _post(link, {'level': x.round()});
              _send?.cancel();
              _send = Timer(const Duration(milliseconds: 600), () {
                if (mounted) setState(() => _drag = null);
              });
            },
          ),
        );
        final mute = IconButton(
          padding: EdgeInsets.zero,
          constraints: BoxConstraints.tightFor(width: compact ? 26 : 40, height: compact ? 26 : 40),
          iconSize: compact ? 17 : 24,
          color: muted ? warnColor : softText,
          icon: Icon(muted ? Icons.volume_off : Icons.volume_up),
          onPressed: () => _post(link, {'muted': !muted}),
        );
        if (compact) {
          return Row(mainAxisSize: MainAxisSize.min, children: [mute, SizedBox(width: 76, child: slider)]);
        }
        return SizedBox(
          height: 36,
          child: Row(
            children: [
              mute,
              Expanded(child: slider),
              SizedBox(width: 34, child: Label('${level.round()}', size: 12)),
            ],
          ),
        );
      },
    );
  }
}
