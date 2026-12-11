// One screen: its widgets placed on the grid for the current orientation (SCREENS-AND-WIDGETS §1–2).

import 'package:material_ui/material_ui.dart';

import '../data/dark_off.dart';
import '../layout/layout_sync.dart';
import '../layout/size_class.dart';
import '../widgets/clock.dart' show parseColor;
import '../widgets/common.dart';
import '../widgets/registry.dart';
import 'top_bar.dart';

/// The widgets of [screen] that show in this orientation, with their placements.
Iterable<(Section, Map<String, dynamic>)> placed(Section screen, bool landscape) sync* {
  for (final w in ((screen['widgets'] as List?) ?? const []).cast<Section>()) {
    final p = w[landscape ? 'landscape' : 'portrait'];
    if (p is Map<String, dynamic>) yield (w, p);
  }
}

class ScreenView extends StatelessWidget {
  const ScreenView({super.key, required this.screen, required this.landscape});
  final Section screen;
  final bool landscape;

  static const gap = 6.0;

  @override
  Widget build(BuildContext context) {
    final hud = Hud.of(context);
    final grid = landscape ? landscapeGrid : portraitGrid;
    final topBar = screen['showTopBar'] == true;
    final bg = '${screen['background'] ?? '#000000'}'.toUpperCase();
    final plain = bg == '#000000'; // the default: the mockup's near-black with two soft glows
    final hasClock = placed(screen, landscape).any((e) => e.$1['type'] == 'clock');
    return ColoredBox(
      color: plain ? bgColor : parseColor(bg),
      child: Stack(
        children: [
          if (plain) Positioned.fill(child: _Glows(themeOf(hud.layout))),
          Padding(
            padding: const EdgeInsets.all(gap / 2),
            child: Column(
              children: [
                if (topBar)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(gap / 2, gap / 2, gap / 2, gap),
                    child: SizedBox(
                      height: 30,
                      child: TopBar(hasClock: hasClock, title: '${screen['name'] ?? ''}'),
                    ),
                  ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final cw = box.maxWidth / grid.cols, ch = box.maxHeight / grid.rows;
                      return Stack(
                        children: [
                          for (final (w, p) in placed(screen, landscape))
                            Positioned(
                              key: ValueKey(w['id']),
                              left: (p['x'] as num) * cw + gap / 2,
                              top: (p['y'] as num) * ch + gap / 2,
                              width: (p['w'] as num) * cw - gap,
                              height: (p['h'] as num) * ch - gap,
                              child: RepaintBoundary(
                                child: buildHudWidget(
                                  '${w['type']}',
                                  Cell(
                                    '${w['id']}',
                                    hud.registry.settingsOf(w),
                                    (p['w'] as num).toInt(),
                                    (p['h'] as num).toInt(),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          // The dark countdown, small, under the settings button (or in the corner on screens without a top bar).
          Positioned(top: topBar ? gap + 30 + 4 : gap, right: gap, child: const _DarkCountdown()),
        ],
      ),
    );
  }
}

class _DarkCountdown extends StatelessWidget {
  const _DarkCountdown();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: darkOff,
    builder: (context, _) {
      final left = darkOff.left;
      if (left == null) return const SizedBox.shrink();
      return Pill(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.bedtime_outlined, size: 11, color: dimText),
            const SizedBox(width: 4),
            Text(countdownText(left), style: monoStyle.copyWith(fontSize: 11, color: softText)),
          ],
        ),
      );
    },
  );
}

/// Two large soft lights behind the widgets (the theme's colours, top left and bottom right): plain radial gradients,
/// painted once in their own layer. The mockup blurs coloured circles, which would cost the phone's GPU every frame.
class _Glows extends StatelessWidget {
  const _Glows(this.theme);
  final HudTheme theme;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        Positioned(left: -160, top: -190, width: 460, height: 460, child: _Glow(theme.glow1.withAlpha(0x2E))),
        Positioned(right: -170, bottom: -210, width: 500, height: 500, child: _Glow(theme.glow2.withAlpha(0x24))),
      ],
    ),
  );
}

class _Glow extends StatelessWidget {
  const _Glow(this.color);
  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)], stops: const [0.15, 1]),
    ),
  );
}
