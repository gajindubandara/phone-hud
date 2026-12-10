// Merging layout sections by revision (CONNECTION §6). Must decide exactly like the agent's layout/sync.py:
//
//   keep the one with the higher revision
//   same revision but different content → keep the later updatedAt
//   still equal                          → keep the one whose updatedBy sorts first
//   (and if even that is equal, the smaller canonical JSON, so both sides still agree)

import 'dart:convert';

typedef Section = Map<String, dynamic>;

Object? _sorted(Object? v) {
  if (v is Map) {
    final keys = v.keys.map((k) => k.toString()).toList()..sort();
    return {for (final k in keys) k: _sorted(v[k])};
  }
  if (v is List) return v.map(_sorted).toList();
  return v;
}

/// The same text as Python's `json.dumps(v, sort_keys=True, separators=(",", ":"))`, which escapes
/// every non-ASCII character as \uXXXX.
String canon(Object? v) {
  final s = jsonEncode(_sorted(v));
  final out = StringBuffer();
  for (final c in s.codeUnits) {
    if (c < 0x80) {
      out.writeCharCode(c);
    } else {
      out.write('\\u${c.toRadixString(16).padLeft(4, '0')}');
    }
  }
  return out.toString();
}

bool same(Section? a, Section? b) => a != null && b != null && canon(a) == canon(b);

int _rev(Section s) => (s['revision'] as num?)?.toInt() ?? 0;

/// A stamp with a time zone, or null (Python treats one without a zone as unreadable too).
DateTime? _when(Section s) {
  final t = s['updatedAt'];
  if (t is! String || t.isEmpty) return null;
  final d = DateTime.tryParse(t);
  return d != null && d.isUtc ? d : null;
}

/// The copy of a section to keep.
Section winner(Section a, Section b) {
  final ra = _rev(a), rb = _rev(b);
  if (ra != rb) return ra > rb ? a : b;
  final ca = canon(a), cb = canon(b);
  if (ca == cb) return a;
  final ta = _when(a), tb = _when(b);
  if ((ta == null) != (tb == null)) return ta == null ? b : a; // an unreadable stamp loses
  if (ta != null && tb != null && ta != tb) return ta.isAfter(tb) ? a : b;
  final ba = '${a['updatedBy'] ?? ''}', bb = '${b['updatedBy'] ?? ''}';
  if (ba != bb) return ba.compareTo(bb) < 0 ? a : b;
  return ca.compareTo(cb) <= 0 ? a : b;
}
