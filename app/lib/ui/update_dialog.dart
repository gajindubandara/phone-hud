// The phone app's update offer (data/app_update.dart): a small green "Update" pill in the top bar and the dialog it
// opens (what's new, Later / Update, download progress). Settings has the same under "Updates".

import 'package:material_ui/material_ui.dart';

import '../connection/link.dart';
import '../data/app_update.dart';
import '../widgets/common.dart';

class UpdatePill extends StatelessWidget {
  const UpdatePill({super.key, required this.wide});
  final bool wide;

  @override
  Widget build(BuildContext context) => Pill(
    padding: wide ? const EdgeInsets.fromLTRB(8, 5, 10, 5) : const EdgeInsets.all(6),
    border: const Color(0x5934D399),
    onTap: () => showUpdate(context),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.system_update_rounded, size: 15, color: okColor),
        if (wide) ...[
          const SizedBox(width: 5),
          const Text('Update', style: TextStyle(color: okColor, fontWeight: FontWeight.w600, fontSize: 12)),
        ],
      ],
    ),
  );
}

Future<void> showUpdate(BuildContext context) => showDialog<void>(
  context: context,
  barrierColor: const Color(0xB3000000),
  builder: (ctx) => Dialog(
    backgroundColor: const Color(0xFF0E1014),
    insetPadding: const EdgeInsets.all(24),
    shape: const RoundedRectangleBorder(borderRadius: tileRadius, side: BorderSide(color: glassBorder)),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: ListenableBuilder(
        listenable: appUpdate,
        builder: (ctx, _) {
          final u = appUpdate;
          final rel = u.latest;
          final busy = u.status == UpdateStatus.downloading || u.status == UpdateStatus.installing;
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const CardTitle('Update', okColor),
                const SizedBox(height: 10),
                Text(
                  rel == null ? 'HUD ${Link.appVersion}' : 'HUD ${rel.version} is available (this phone has ${Link.appVersion}).',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                if (rel != null && rel.notes.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 160),
                    child: SingleChildScrollView(
                      child: Text(rel.notes, style: const TextStyle(color: softText, fontSize: 13)),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                if (u.status == UpdateStatus.downloading) ...[
                  LinearProgressIndicator(value: u.progress, color: okColor, backgroundColor: glassBorder),
                  const SizedBox(height: 6),
                  Text('Downloading… ${(u.progress * 100).round()}%', style: const TextStyle(color: dimText, fontSize: 12)),
                ] else if (u.error.isNotEmpty)
                  Text(u.error, style: TextStyle(color: u.status == UpdateStatus.error ? warnColor : softText, fontSize: 12))
                else
                  const Text(
                    "Android then asks you to install it; your pairings and settings stay.",
                    style: TextStyle(color: dimText, fontSize: 12),
                  ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: busy
                          ? null
                          : () {
                              u.later();
                              Navigator.of(ctx).pop();
                            },
                      child: const Text('Later'),
                    ),
                    const SizedBox(width: 6),
                    FilledButton(
                      onPressed: busy || !u.available ? null : u.install,
                      child: const Text('Update'),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    ),
  ),
);
