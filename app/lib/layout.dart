/// The deck's pages and tiles, as the user set them up. Saved in Store.
library;

import 'protocol/msg.dart';

part 'workflow_tile.dart';

enum PageKind { pinned, windows, stats, custom, workflows, clock, system, media, aiLimits, batteries, todo, claude, github, buds, server, keyboard, game }

sealed class Tile {
  const Tile();
  Map<String, Object?> toJson();

  /// Null for a kind this version doesn't know (saved by a newer one).
  static Tile? fromJson(Map<String, Object?> j) => switch (j['kind']) {
        'app' => AppTile(j['appId'] as String, j['name'] as String? ?? ''),
        'media' => MediaTile(j['op'] as String),
        'volume' => VolumeTile(j['op'] as String),
        'keys' => KeysTile(j['combo'] as String, j['label'] as String),
        'empty' => const EmptyTile(),
        'workflow' => WorkflowTile.fromJson(j),
        _ => null,
      };
}

/// A pinned app. [name] is kept so the tile reads well while the laptop is away.
class AppTile extends Tile {
  const AppTile(this.appId, this.name);
  final String appId, name;
  @override
  Map<String, Object?> toJson() => {'kind': 'app', 'appId': appId, 'name': name};
}

/// A kept-empty spot on a pinned page, so the apps after it stay where they are.
class EmptyTile extends Tile {
  const EmptyTile();
  @override
  Map<String, Object?> toJson() => {'kind': 'empty'};
}

/// playpause, next, prev or stop.
class MediaTile extends Tile {
  const MediaTile(this.op);
  final String op;
  @override
  Map<String, Object?> toJson() => {'kind': 'media', 'op': op};
}

/// up, down, mute or slider.
class VolumeTile extends Tile {
  const VolumeTile(this.op);
  final String op;
  @override
  Map<String, Object?> toJson() => {'kind': 'volume', 'op': op};
}

class KeysTile extends Tile {
  const KeysTile(this.combo, this.label);
  final String combo, label;
  @override
  Map<String, Object?> toJson() => {'kind': 'keys', 'combo': combo, 'label': label};
}

class DeckPage {
  DeckPage({required this.id, required this.kind, required this.title, List<Tile>? tiles, this.hidden = false}) : tiles = tiles ?? [];
  String id;
  PageKind kind;
  String title;
  List<Tile> tiles;

  /// Kept in the list, with what's on it, but not on the deck.
  bool hidden;

  Map<String, Object?> toJson() => {'id': id, 'kind': kind.name, 'title': title, 'tiles': [for (final t in tiles) t.toJson()], if (hidden) 'hidden': true};

  static DeckPage? fromJson(Map<String, Object?> j) {
    final kind = PageKind.values.asNameMap()[j['kind']];
    if (kind == null) return null;
    final title = j['title'] as String;
    return DeckPage(
      id: j['id'] as String,
      kind: kind,
      // The taskbar page was first called "Windows"; a name the user chose stays.
      title: kind == PageKind.windows && title == 'Windows' ? 'Taskbar' : title,
      tiles: [for (final t in j['tiles'] as List? ?? const []) ?Tile.fromJson(t as Map<String, Object?>)],
      hidden: j['hidden'] as bool? ?? false,
    );
  }

  static String newId() => 'p${DateTime.now().microsecondsSinceEpoch}';
}

class Layout {
  Layout(this.pages);
  final List<DeckPage> pages;

  int get statsIndex => pages.indexWhere((p) => p.kind == PageKind.stats);

  int get mediaIndex => pages.indexWhere((p) => p.kind == PageKind.media);

  /// There's always a media page (it can be hidden): it comes and goes on the
  /// deck with the music, where the user put it. Layouts without one get it last.
  void addMediaPage() {
    if (mediaIndex < 0) pages.add(_mediaPage());
  }

  static DeckPage _mediaPage() => DeckPage(id: 'media', kind: PageKind.media, title: 'Now playing');

  static Layout initial() => Layout([
        DeckPage(id: 'pinned', kind: PageKind.pinned, title: 'Pinned'),
        DeckPage(id: 'windows', kind: PageKind.windows, title: 'Taskbar'),
        DeckPage(id: 'stats', kind: PageKind.stats, title: 'Game stats'),
        _mediaPage(),
      ]);

  Map<String, Object?> toJson() => {'pages': [for (final p in pages) p.toJson()]};

  factory Layout.fromJson(Map<String, Object?> j) =>
      Layout([for (final p in j['pages'] as List? ?? const []) ?DeckPage.fromJson(p as Map<String, Object?>)]);
}
