// One screen: its widgets placed on the grid for the current orientation (SCREENS-AND-WIDGETS §1–2).

import 'package:material_ui/material_ui.dart';

import '../layout/layout_sync.dart';
import '../layout/size_class.dart';
import '../widgets/clock.dart' show parseColor;
import '../widgets/common.dart';
import '../widgets/registry.dart';
import '../widgets/switcher.dart';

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
    return ColoredBox(
      color: parseColor('${screen['background'] ?? '#000000'}'),
      child: Padding(
        padding: const EdgeInsets.all(gap / 2),
        child: Column(children: [
          if (topBar)
            const SizedBox(
              height: 26,
              child: SwitcherWidget(Cell('top-bar', {'showConnection': true, 'whenOne': 'status'}, 4, 1)),
            ),
          Expanded(
            child: LayoutBuilder(builder: (context, box) {
              final cw = box.maxWidth / grid.cols, ch = box.maxHeight / grid.rows;
              return Stack(children: [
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
                        Cell('${w['id']}', hud.registry.settingsOf(w), (p['w'] as num).toInt(), (p['h'] as num).toInt()),
                      ),
                    ),
                  ),
              ]);
            }),
          ),
        ]),
      ),
    );
  }
}
