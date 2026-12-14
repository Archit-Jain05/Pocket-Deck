import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';
import 'tile.dart';
import 'widget_watch.dart';

IconData batteryIcon(String kind) => switch (kind) {
      'laptop' => LucideIcons.laptop,
      'phone' => LucideIcons.smartphone,
      'earbuds' || 'headphones' => LucideIcons.headphones,
      'mouse' => LucideIcons.mouse,
      'keyboard' => LucideIcons.keyboard,
      'gamepad' => LucideIcons.gamepad2,
      'speaker' => LucideIcons.speaker,
      _ => LucideIcons.bluetooth,
    };

/// Green, unless it's running low off the charger (as the desktop widget).
Color batteryColor(int level, bool charging) => charging || level > 20 ? C.good : (level > 10 ? C.watch : C.error);

/// The laptop's and its devices' batteries as ring tiles, four to a row, two
/// rows at most. No scrolling.
class BatteriesPage extends StatelessWidget {
  const BatteriesPage({super.key, required this.session});
  final Session session;

  static const _columns = 4;

  @override
  Widget build(BuildContext context) => WidgetWatch(
        session: session,
        kind: 'batteries',
        child: ValueListenableBuilder(
          valueListenable: session.widgets.batteries,
          builder: (context, batteries, _) {
            if (batteries == null) return const EmptyNote('Waiting for the laptop…');
            final items = batteries.items.take(2 * _columns).toList();
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(spacing: 8, children: [
                for (var from = 0; from < items.length; from += _columns)
                  Expanded(
                    child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: [
                      for (var i = from; i < from + _columns; i++)
                        Expanded(child: i < items.length ? BatteryTile(items[i]) : const SizedBox.shrink()),
                    ]),
                  ),
                if (!batteries.pulse)
                  Text("Pulse isn't running on the laptop, so there are no device batteries.",
                      textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: C.muted)),
              ]),
            );
          },
        ),
      );
}

/// One ring tile: a device's battery.
class BatteryTile extends StatelessWidget {
  const BatteryTile(this.item, {super.key});
  final DeviceBattery item;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final level = item.level;
    return Glass(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(children: [
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: 1,
                child: FittedBox(
                  child: SizedBox.square(
                    dimension: 96,
                    child: Stack(alignment: Alignment.center, children: [
                      SizedBox.expand(
                        child: CircularProgressIndicator(
                          value: (level ?? 0) / 100,
                          strokeWidth: 8,
                          strokeAlign: BorderSide.strokeAlignInside,
                          strokeCap: StrokeCap.round,
                          color: batteryColor(level ?? 0, item.charging),
                          backgroundColor: const Color(0xFF2C2C2E), // a neutral track, so the green stands out
                        ),
                      ),
                      Icon(batteryIcon(item.kind), size: 40, color: C.text),
                    ]),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (item.charging) Semantics(label: 'Charging', child: const Icon(LucideIcons.zap, size: 16, color: C.good)),
              Text(level == null ? '—' : '$level%', style: t.titleLarge!.copyWith(fontWeight: FontWeight.w600, fontFeatures: tnum)),
            ]),
          ),
          Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall!.copyWith(color: C.muted)),
        ]),
      ),
    );
  }
}
