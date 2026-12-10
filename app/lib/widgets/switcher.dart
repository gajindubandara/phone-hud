// Machine switcher (CONNECTION §4): a button per machine when two or more paired machines are on (the selected one
// highlighted, a tap selects); otherwise a status line (`● Laptop · USB`), or nothing, as set.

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
        final on = link.machinesOn;
        if (on.length >= 2 && link.problem == LinkProblem.none) return _buttons(context, hud, link, on);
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
          if (link.agentOld) 'update HUD',
        ];
        final tile = Tile(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Center(
            child: FittedBox(
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.circle, color: link.agentOld ? upColor : color, size: 14),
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

  Widget _buttons(BuildContext context, Hud hud, Link link, List<String> on) {
    final showHow = cell.settings['showConnection'] != false;
    return Row(children: [
      for (final id in on) ...[
        if (id != on.first) const SizedBox(width: 6),
        Expanded(
          child: GestureDetector(
            onTap: () => link.choose(id),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: id == link.machineId ? const Color(0xFF1D3442) : tileColor,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: id == link.machineId ? cpuColor : Colors.transparent, width: 2),
              ),
              child: Center(
                child: FittedBox(
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.circle,
                        size: 14,
                        color: id == link.machineId && !link.online ? upColor : okColor),
                    const SizedBox(width: 8),
                    Text(
                      [link.paired[id]?.name ?? hud.layout.machineName(id), if (showHow) link.via(id) ?? '…']
                          .join(' · '),
                      style: const TextStyle(color: Colors.white, fontSize: 20),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ],
    ]);
  }
}
