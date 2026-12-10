// Machine switcher. Buttons per machine come with discovery and the second machine (phase 6); with one machine
// it is a status line (`● Laptop · USB`) or nothing, as set.

import 'package:material_ui/material_ui.dart';

import '../data/topics.dart';
import 'common.dart';

class SwitcherWidget extends StatelessWidget {
  const SwitcherWidget(this.cell, {super.key});
  final Cell cell;

  @override
  Widget build(BuildContext context) {
    final hud = Hud.of(context);
    final link = hud.link;
    return ListenableBuilder(
      listenable: Listenable.merge([link, hud.layout]),
      builder: (context, _) {
        if (cell.settings['whenOne'] == 'hide' && link.online) return const SizedBox.shrink();
        final (color, word) = switch (link.state) {
          LinkState.online => (okColor, null),
          LinkState.connecting => (upColor, 'connecting'),
          LinkState.offline => (dimText, 'offline'),
        };
        final how = link.address.startsWith('127.0.0.1') || link.address.startsWith('localhost') ? 'USB' : 'Wi-Fi';
        final parts = [
          hud.layout.machineName(link.machineId),
          if (word != null) word else if (cell.settings['showConnection'] != false) how,
        ];
        return Tile(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Center(
            child: FittedBox(
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.circle, color: color, size: 14),
                const SizedBox(width: 8),
                Text(parts.join(' · '), style: const TextStyle(color: Colors.white, fontSize: 20)),
              ]),
            ),
          ),
        );
      },
    );
  }
}
