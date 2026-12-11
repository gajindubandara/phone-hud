// Process list (topic `processes`): rows [[pid, cpu %, MB]] by CPU plus a pid → name map. Sorting, grouping and
// search happen here on the phone; tapping a row offers to end it (the agent checks the name still matches).

import 'package:material_ui/material_ui.dart';

import '../connection/link.dart';
import 'common.dart';

class _Row {
  _Row(this.name, this.pids, this.cpu, this.mem);
  final String name;
  final List<int> pids;
  double cpu;
  double mem;
}

class ProcessListWidget extends StatefulWidget {
  const ProcessListWidget(this.cell, {super.key});
  final Cell cell;

  @override
  State<ProcessListWidget> createState() => _ProcessListWidgetState();
}

class _ProcessListWidgetState extends State<ProcessListWidget> {
  late String _sort = widget.cell.text('sort', 'cpu');
  late bool _grouped = widget.cell.settings['grouped'] != false;
  String _search = '';

  List<_Row> _rows(Map<String, dynamic> data) {
    final rows = (data['rows'] as List?) ?? const [];
    final names = (data['names'] as Map<String, dynamic>?) ?? const {};
    final out = <String, _Row>{};
    final list = <_Row>[];
    final q = _search.toLowerCase();
    for (final r in rows) {
      final pid = (r[0] as num).toInt();
      final name = names['$pid'] as String? ?? '?';
      if (q.isNotEmpty && !name.toLowerCase().contains(q)) continue;
      final cpu = num0(r[1]), mem = num0(r[2]);
      if (_grouped) {
        final g = out[name.toLowerCase()];
        if (g == null) {
          out[name.toLowerCase()] = _Row(name, [pid], cpu, mem);
        } else {
          g.pids.add(pid);
          g.cpu += cpu;
          g.mem += mem;
        }
      } else {
        list.add(_Row(name, [pid], cpu, mem));
      }
    }
    final all = _grouped ? out.values.toList() : list;
    switch (_sort) {
      case 'mem':
        all.sort((a, b) => b.mem.compareTo(a.mem));
      case 'name':
        all.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      default:
        all.sort((a, b) => b.cpu != a.cpu ? b.cpu.compareTo(a.cpu) : b.mem.compareTo(a.mem));
    }
    final max = widget.cell.number('rows', 20).toInt();
    return all.length > max ? all.sublist(0, max) : all;
  }

  @override
  Widget build(BuildContext context) {
    final showSearch = widget.cell.settings['showSearch'] != false;
    return Tile(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
      child: Column(
        children: [
          SizedBox(
            height: 30,
            child: Row(
              children: [
                if (showSearch)
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 240), child: _searchBox()),
                    ),
                  )
                else
                  const Spacer(),
                const SizedBox(width: 8),
                Pill(
                  selected: _grouped,
                  padding: const EdgeInsets.all(6),
                  onTap: () => setState(() => _grouped = !_grouped),
                  child: const Icon(Icons.workspaces_outline, size: 15),
                ),
                const SizedBox(width: 6),
                Segmented<String>(
                  items: const [('cpu', 'CPU', cpuColor), ('mem', 'RAM', memColor), ('name', 'A–Z', Colors.white)],
                  value: _sort,
                  onChanged: (v) => setState(() => _sort = v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          const Divider(height: 1, color: Color(0x12FFFFFF)),
          Expanded(
            child: TopicView(
              topic: 'processes',
              label: 'Processes',
              builder: (context, data) {
                final rows = _rows(data);
                if (rows.isEmpty) {
                  return const Center(
                    child: Text('No matching processes', style: TextStyle(color: dimText, fontSize: 13)),
                  );
                }
                var topMem = 1024.0; // bars for memory: against the biggest row, at least 1 GB
                for (final r in rows) {
                  if (r.mem > topMem) topMem = r.mem;
                }
                return LayoutBuilder(
                  builder: (context, box) {
                    final wide = box.maxWidth >= 460;
                    return ListView.builder(
                      padding: const EdgeInsets.only(top: 2),
                      itemExtent: 32,
                      itemCount: rows.length,
                      itemBuilder: (context, i) => _line(context, rows[i], topMem, wide),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // The icon beside a collapsed field (no padding of its own), so the text and its hint sit exactly in the middle.
  Widget _searchBox() => Container(
    height: 30,
    padding: const EdgeInsets.symmetric(horizontal: 9),
    decoration: BoxDecoration(
      color: const Color(0x0FFFFFFF),
      borderRadius: BorderRadius.circular(9),
      border: Border.all(color: glassBorder),
    ),
    child: Row(
      children: [
        const Icon(Icons.search_rounded, size: 15, color: dimText),
        const SizedBox(width: 7),
        Expanded(
          child: TextField(
            textAlignVertical: TextAlignVertical.center,
            style: const TextStyle(fontSize: 12.5, color: Colors.white, height: 1.2),
            cursorColor: memColor,
            cursorHeight: 14,
            decoration: const InputDecoration(
              isCollapsed: true,
              hintText: 'Search process…',
              hintStyle: TextStyle(fontSize: 12.5, color: Color(0x66FFFFFF), height: 1.2),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
            ),
            onChanged: (s) => setState(() => _search = s.trim()),
          ),
        ),
      ],
    ),
  );

  Widget _line(BuildContext context, _Row r, double topMem, bool wide) {
    final byMem = _sort == 'mem';
    final cpu = '${r.cpu.toStringAsFixed(r.cpu < 10 ? 1 : 0)}%';
    final value = byMem ? mb(r.mem) : cpu;
    final other = byMem ? cpu : mb(r.mem);
    // CPU: a full bar at 25 % of the machine; memory: against the biggest row.
    final fill = byMem ? r.mem / topMem : r.cpu / 25;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => _confirmEnd(context, r),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          children: [
            if (r.pids.length > 1) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(color: const Color(0x0FFFFFFF), borderRadius: BorderRadius.circular(4)),
                child: Text('×${r.pids.length}', style: monoStyle.copyWith(fontSize: 10, color: dimText)),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(
                r.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xE6FFFFFF), fontSize: 13, fontWeight: FontWeight.w500),
              ),
            ),
            if (wide)
              SizedBox(
                width: 70,
                child: Text(
                  other,
                  textAlign: TextAlign.right,
                  style: monoStyle.copyWith(fontSize: 11, color: dimText),
                ),
              ),
            const SizedBox(width: 10),
            SizedBox(
              width: wide ? 110 : 56,
              child: Bar(fill, color: byMem ? memColor : cpuColor, height: 5),
            ),
            SizedBox(
              width: 70,
              child: Text(
                value,
                textAlign: TextAlign.right,
                style: monoStyle.copyWith(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmEnd(BuildContext context, _Row r) async {
    final link = Hud.of(context).link;
    final many = r.pids.length > 1;
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('End ${r.name}?'),
        content: Text(
          many
              ? '${r.pids.length} processes with this name. Unsaved work in them is lost.'
              : 'Process ${r.pids.first}. Unsaved work in it is lost.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          if (!many) TextButton(onPressed: () => Navigator.pop(context, 'tree'), child: const Text('End tree')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: warnColor),
            onPressed: () => Navigator.pop(context, 'one'),
            child: Text(many ? 'End all ${r.pids.length}' : 'End'),
          ),
        ],
      ),
    );
    if (choice == null || !context.mounted) return;
    final msg = await _end(link, r, tree: choice == 'tree');
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  static Future<String> _end(Link link, _Row r, {required bool tree}) async {
    final c = link.client;
    if (c == null) return 'Not connected';
    var ended = 0;
    String? problem;
    for (final pid in r.pids) {
      try {
        final (status, body) = await c.postJson('/api/processes/$pid/end', {'name': r.name, 'tree': tree});
        if (status == 200) {
          ended++;
        } else {
          problem = '${body['detail'] ?? 'refused ($status)'}';
        }
      } catch (e) {
        problem = 'No answer';
      }
    }
    if (problem == null) return ended > 1 ? 'Ended $ended processes' : 'Ended ${r.name}';
    return ended > 0 ? 'Ended $ended of ${r.pids.length}: $problem' : problem;
  }
}
