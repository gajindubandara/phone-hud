// Size classes (SCREENS-AND-WIDGETS §3): each widget draws itself by the size it was given.
//
//   XS 1×1 · S 2×1, 1×2 · M 2×2, 4×1 · L 4×2, 2×3 · XL 4×3 and bigger

enum SizeClass { xs, s, m, l, xl }

SizeClass sizeClassOf(int w, int h) {
  final area = w * h;
  if (area <= 1) return SizeClass.xs;
  if (area == 2) return SizeClass.s;
  if (area <= 4) return SizeClass.m;
  if (area <= 8) return SizeClass.l;
  return SizeClass.xl;
}

extension SizeClassCompare on SizeClass {
  bool operator >=(SizeClass other) => index >= other.index;
  bool operator <(SizeClass other) => index < other.index;
}

/// Grid (SCREENS-AND-WIDGETS §1): columns × rows for the Huawei's 18:9 screen.
const portraitGrid = (cols: 4, rows: 8);
const landscapeGrid = (cols: 8, rows: 4);
