// The Now Playing card under Home's (then smaller) clock: album picture, title and artist, the progress line with
// times, previous / play-pause / next and the volume. Wide (landscape): one row; tall (portrait): stacked.
// Topics `media`, `volume`.

import 'package:material_ui/material_ui.dart';

import 'common.dart';
import 'music.dart';

class NowPlayingCard extends StatelessWidget {
  const NowPlayingCard({super.key});

  @override
  Widget build(BuildContext context) {
    final hud = Hud.of(context);
    final t = hud.topics['media'];
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Color(0x0DFFFFFF),
        borderRadius: BorderRadius.all(Radius.circular(20)),
        border: Border.fromBorderSide(BorderSide(color: glassBorder)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: ListenableBuilder(
          listenable: t,
          builder: (context, _) {
            final m = t.value;
            if (!t.has || m['active'] != true) {
              return Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.music_off_rounded, color: dimText, size: 22),
                    const SizedBox(width: 10),
                    Text(
                      'Nothing playing on ${hud.layout.machineName(hud.link.machineId)}',
                      style: const TextStyle(color: dimText, fontSize: 15),
                    ),
                  ],
                ),
              );
            }
            return _Player(m);
          },
        ),
      ),
    );
  }
}

class _Player extends StatelessWidget {
  const _Player(this.m);
  final Map<String, dynamic> m;

  @override
  Widget build(BuildContext context) {
    final link = Hud.of(context).link;
    final playing = m['playing'] == true;
    final can = (m['can'] as Map<String, dynamic>?) ?? const {};
    final title = (m['title'] as String?)?.trim().isNotEmpty == true ? m['title'] as String : 'Unknown';
    final artist = (m['artist'] as String?) ?? '';
    final dur = m['duration'], pos = m['position'];
    final timed = dur is num && dur > 0 && pos is num;

    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth > box.maxHeight * 2.2;
        final h = box.maxHeight;

        Widget skip(IconData icon, String action) => IconButton(
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 44, height: 44),
          iconSize: 30,
          color: Colors.white,
          disabledColor: dimText,
          icon: Icon(icon),
          onPressed: can[action] == false ? null : () => mediaAction(link, action),
        );
        final play = GestureDetector(
          onTap: (playing ? can['pause'] : can['play']) == false ? null : () => mediaAction(link, 'toggle'),
          child: Container(
            width: 58,
            height: 58,
            decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
            child: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.black, size: 34),
          ),
        );
        final controls = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            skip(Icons.skip_previous_rounded, 'previous'),
            const SizedBox(width: 10),
            play,
            const SizedBox(width: 10),
            skip(Icons.skip_next_rounded, 'next'),
          ],
        );
        final words = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: wide ? 22 : 19, fontWeight: FontWeight.w700, height: 1.2),
            ),
            if (artist.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 15, color: softText, height: 1.2),
              ),
            ],
          ],
        );
        final progress = timed
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Bar(pos / dur, color: themeOf(Hud.of(context).layout).accent, height: 5),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Text(duration(pos), style: monoStyle.copyWith(fontSize: 11, color: dimText)),
                      const Spacer(),
                      Text(duration(dur), style: monoStyle.copyWith(fontSize: 11, color: dimText)),
                    ],
                  ),
                ],
              )
            : const SizedBox.shrink();

        if (wide) {
          return Row(
            children: [
              SizedBox.square(dimension: h, child: AlbumArt(m['artId'] as String?)),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [words, const SizedBox(height: 14), progress],
                ),
              ),
              const SizedBox(width: 20),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  controls,
                  if (box.maxWidth >= 560 && h >= 120) ...[
                    const SizedBox(height: 10),
                    const SizedBox(width: 170, child: VolumeControl(compact: true)),
                  ],
                ],
              ),
            ],
          );
        }
        final art = (h * 0.34).clamp(56.0, 120.0);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SizedBox.square(dimension: art, child: AlbumArt(m['artId'] as String?)),
                const SizedBox(width: 14),
                Expanded(child: words),
              ],
            ),
            const Spacer(),
            progress,
            const Spacer(),
            Center(child: controls),
            if (h >= 240) ...[const SizedBox(height: 10), const Center(child: VolumeControl(compact: true))],
          ],
        );
      },
    );
  }
}
