// Home's Gaming view (data/home_mode.dart): the game's name and how long it has run, over the computer's CPU, GPU,
// RAM and network cards (the same cards as the Resources screen, with their temperatures). The topics are subscribed
// only while this view is on screen (ui/hud_page.dart).

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/home_mode.dart';
import 'common.dart';
import 'resources.dart';

class GamingCard extends StatelessWidget {
  const GamingCard({super.key});

  @override
  Widget build(BuildContext context) {
    final hud = Hud.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth > box.maxHeight * 1.4;
        // Landscape: four tall cards side by side (with charts); portrait: four one-row cards stacked.
        Cell cell(String type, int w, Map<String, dynamic> extra) =>
            Cell('gaming-$type', hud.registry.settingsOf({'type': type, 'settings': extra}), w, wide ? 2 : 1);
        final cards = <Widget>[
          CpuWidget(cell('cpu', wide ? 2 : 4, {'showCores': false})),
          GpuWidget(cell('gpu', wide ? 2 : 4, const {})),
          MemoryWidget(cell('memory', wide ? 2 : 4, const {})),
          NetworkWidget(cell('network', wide ? 2 : 4, {'showIp': false})),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _Header(),
            const SizedBox(height: 8),
            Expanded(
              child: wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, c) in cards.indexed) ...[if (i > 0) const SizedBox(width: 8), Expanded(child: c)],
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, c) in cards.indexed) ...[
                          if (i > 0) const SizedBox(height: 8),
                          Expanded(child: c),
                        ],
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// "🎮 Cyberpunk 2077 · 1 h 23 min    144 FPS": the time redrawn twice a minute; the frame rate (from RivaTuner,
/// when MSI Afterburner runs on the computer) with each reading, every 2 s.
class _Header extends StatefulWidget {
  const _Header();

  @override
  State<_Header> createState() => _HeaderState();
}

class _HeaderState extends State<_Header> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  static String played(Duration d) {
    if (d.inMinutes < 1) return 'just started';
    if (d.inHours < 1) return '${d.inMinutes} min';
    return '${d.inHours} h ${d.inMinutes % 60} min';
  }

  static Color _fpsColor(int fps) => fps >= 60 ? okColor : (fps >= 30 ? upColor : warnColor);

  @override
  Widget build(BuildContext context) {
    final topic = Hud.of(context).topics['game'];
    return ListenableBuilder(listenable: topic, builder: (context, _) => _row(topic.value['fps']));
  }

  Widget _row(Object? fpsValue) {
    final (name, since) = homeMode.game;
    final fps = fpsValue is num ? fpsValue.round() : null;
    return Row(
      children: [
        const Icon(Icons.sports_esports_rounded, size: 18, color: gpuColor),
        const SizedBox(width: 8),
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
              if (since != null)
                Text(
                  '  ·  ${played(DateTime.now().difference(since))}',
                  style: monoStyle.copyWith(fontSize: 12, color: dimText),
                ),
            ],
          ),
        ),
        if (fps != null)
          Pill(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$fps',
                    style: TextStyle(color: _fpsColor(fps), fontWeight: FontWeight.w700),
                  ),
                  const TextSpan(text: ' FPS', style: TextStyle(color: dimText, fontSize: 11)),
                ],
              ),
              style: monoStyle.copyWith(fontSize: 15),
            ),
          ),
      ],
    );
  }
}
