// Machine switcher. Buttons per machine come with the second machine (phase 7); with one machine it is a status
// line (`● Laptop · USB`) or nothing, as set.

import 'package:material_ui/material_ui.dart';

import '../connection/link.dart';
import '../data/topics.dart';
import '../ui/pair_page.dart';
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
        final (color, word) = switch ((link.problem, link.state)) {
          (LinkProblem.notPaired, _) => (warnColor, 'not paired'),
          (LinkProblem.identityChanged, _) => (warnColor, 'pair again'),
          (_, LinkState.online) => (okColor, null),
          (_, LinkState.connecting) => (upColor, 'connecting'),
          (_, LinkState.offline) => (dimText, 'offline'),
        };
        final how = link.viaUsb ? 'USB' : 'Wi-Fi';
        final parts = [
          if (link.problem == LinkProblem.notPaired) 'No computer' else hud.layout.machineName(link.machineId),
          if (word != null) word else if (cell.settings['showConnection'] != false) how,
        ];
        final tile = Tile(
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
        if (link.problem == LinkProblem.none) return tile;
        // Not paired / pair again: a tap goes straight to pairing.
        return GestureDetector(
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PairPage())),
          child: tile,
        );
      },
    );
  }
}
