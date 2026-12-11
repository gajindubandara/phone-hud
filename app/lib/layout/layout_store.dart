// The phone's copy of the layout document: kept in the app's folder, so screens draw with no computer on, and
// merged section by section with each agent it connects to (CONNECTION §6).

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../platform.dart';

import '../connection/agent_client.dart';
import 'layout_sync.dart';

class LayoutStore extends ChangeNotifier {
  Map<String, dynamic>? _doc;
  File? _file;

  Map<String, dynamic>? get doc => _doc;
  Section? get shared => _doc?['shared'] as Section?;
  Map<String, dynamic> get machines => (_doc?['machines'] as Map<String, dynamic>?) ?? const {};

  Future<void> load() async {
    final dir = await appDir();
    _file = File('$dir/layout.json');
    try {
      if (await _file!.exists()) {
        _doc = jsonDecode(await _file!.readAsString()) as Map<String, dynamic>;
      }
    } catch (e) {
      debugPrint('layout cache unreadable: $e');
    }
  }

  Future<void> _save() async {
    final f = _file;
    if (f == null || _doc == null) return;
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(_doc));
    await tmp.rename(f.path);
  }

  /// Sections from an agent (a sync reply or a whole document) → keep the newer ones.
  Future<bool> merge(Map<String, dynamic> incoming) async {
    var changed = false;
    _doc ??= {'version': 1, 'shared': null, 'machines': <String, dynamic>{}};
    final theirsShared = incoming['shared'];
    if (theirsShared is Map<String, dynamic>) {
      final ours = shared;
      final keep = ours == null ? theirsShared : winner(ours, theirsShared);
      if (!same(keep, ours)) {
        _doc!['shared'] = keep;
        changed = true;
      }
    }
    final theirsMachines = incoming['machines'];
    if (theirsMachines is Map<String, dynamic>) {
      final ours = Map<String, dynamic>.of(machines);
      for (final e in theirsMachines.entries) {
        final mine = ours[e.key] as Section?;
        final theirs = e.value as Section;
        final keep = mine == null ? theirs : winner(mine, theirs);
        if (!same(keep, mine)) {
          ours[e.key] = keep;
          changed = true;
        }
      }
      _doc!['machines'] = ours;
    }
    if (changed) {
      await _save();
      notifyListeners();
    }
    return changed;
  }

  /// On connecting: send every section we have; keep what the agent has newer.
  Future<void> syncWith(AgentClient client) async {
    final body = {'shared': shared, 'machines': machines};
    final (status, reply) = await client.postJson('/api/layout/sync', body);
    if (status == 200) {
      await merge(reply);
    } else {
      // A copy the agent refuses (e.g. an older app's rules): take the agent's own document instead.
      debugPrint('layout sync refused ($status): $reply');
      await merge(await client.getJson('/api/layout'));
    }
  }

  /// After a `layout` event: fetch the agent's document and keep what is newer.
  Future<void> refreshFrom(AgentClient client) async => merge(await client.getJson('/api/layout'));

  /// What the phone shows: the shared screens in order, with the selected machine's own screens where the
  /// machine slot is. Hidden screens are left out.
  List<Section> screensFor(String? machineId) {
    final out = <Section>[];
    final list = (shared?['screens'] as List?) ?? const [];
    for (final s in list.cast<Section>()) {
      if (s['kind'] == 'machineSlot') {
        final m = machineId == null ? null : machines[machineId] as Section?;
        for (final ms in ((m?['screens'] as List?) ?? const []).cast<Section>()) {
          if (ms['hidden'] != true) out.add(ms);
        }
      } else if (s['hidden'] != true) {
        out.add(s);
      }
    }
    return out;
  }

  /// A phone option chosen on the phone (the theme): a new revision of the shared section, which the next sync
  /// (or [syncWith] right away) sends to the computer. The newer choice wins, as for any section.
  Future<bool> setPhoneOption(String key, Object value) async {
    final s = shared;
    if (s == null) return false;
    final copy = jsonDecode(jsonEncode(s)) as Section;
    final phone = (copy['phone'] as Map<String, dynamic>?) ?? <String, dynamic>{};
    if (phone[key] == value) return false;
    phone[key] = value;
    copy['phone'] = phone;
    copy['revision'] = ((copy['revision'] as num?)?.toInt() ?? 0) + 1;
    final t = DateTime.now().toUtc();
    copy['updatedAt'] = '${t.toIso8601String().substring(0, 19)}Z';
    copy['updatedBy'] = 'phone';
    _doc!['shared'] = copy;
    await _save();
    notifyListeners();
    return true;
  }

  Section get phoneOptions => (shared?['phone'] as Section?) ?? const {};
  Section? get weather => shared?['weather'] as Section?;
  String machineName(String? id) => (machines[id] as Section?)?['name'] as String? ?? 'Computer';
}
