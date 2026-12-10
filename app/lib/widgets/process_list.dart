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
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
      child: Column(children: [
        SizedBox(
          height: 34,
          child: Row(children: [
            if (showSearch)
              Expanded(
                child: TextField(
                  style: const TextStyle(fontSize: 14, color: Colors.white),
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'Search',
                    prefixIcon: Icon(Icons.search, size: 18),
                    prefixIconConstraints: BoxConstraints(minWidth: 28),
                    border: InputBorder.none,
                  ),
                  onChanged: (s) => setState(() => _search = s.trim()),
                ),
              )
            else
              const Spacer(),
            _chip('CPU', 'cpu'),
            _chip('Mem', 'mem'),
            _chip('A–Z', 'name'),
            IconButton(
              tooltip: 'Group by name',
              iconSize: 20,
              color: _grouped ? cpuColor : dimText,
              icon: const Icon(Icons.workspaces_outline),
              onPressed: () => setState(() => _grouped = !_grouped),
            ),
          ]),
        ),
        const Divider(height: 1, color: Color(0xFF242B33)),
        Expanded(
          child: TopicView(
            topic: 'processes',
            label: 'Processes',
            builder: (context, data) {
              final rows = _rows(data);
              return ListView.builder(
                itemExtent: 30,
                itemCount: rows.length,
                itemBuilder: (context, i) => _line(context, rows[i]),
              );
            },
          ),
        ),
      ]),
    );
  }

  Widget _chip(String text, String key) => GestureDetector(
        onTap: () => setState(() => _sort = key),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(text,
              style: TextStyle(
                  fontSize: 13, color: _sort == key ? cpuColor : dimText, fontWeight: FontWeight.w600)),
        ),
      );

  Widget _line(BuildContext context, _Row r) => InkWell(
        onTap: () => _confirmEnd(context, r),
        child: Row(children: [
          Expanded(
            child: Text(r.pids.length > 1 ? '${r.name}  ×${r.pids.length}' : r.name,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 14)),
          ),
          SizedBox(
            width: 58,
            child: Text('${r.cpu.toStringAsFixed(r.cpu < 10 ? 1 : 0)}%',
                textAlign: TextAlign.right,
                style: TextStyle(fontSize: 13, color: r.cpu >= 10 ? upColor : softText)),
          ),
          SizedBox(
            width: 72,
            child: Text(mb(r.mem), textAlign: TextAlign.right, style: const TextStyle(fontSize: 13, color: softText)),
          ),
        ]),
      );

  Future<void> _confirmEnd(BuildContext context, _Row r) async {
    final link = Hud.of(context).link;
    final many = r.pids.length > 1;
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('End ${r.name}?'),
        content: Text(many
            ? '${r.pids.length} processes with this name. Unsaved work in them is lost.'
            : 'Process ${r.pids.first}. Unsaved work in it is lost.'),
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
