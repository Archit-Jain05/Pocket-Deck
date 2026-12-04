import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/look/look.dart';
import 'package:pocketdeck/protocol/msg.dart';
import 'package:pocketdeck/session.dart';

/// A session that never connects: tests set its notifiers and read what it sent.
class FakeSession extends Session {
  FakeSession()
      : super(
          open: () => throw UnimplementedError(),
          store: Store(File('${Directory.systemTemp.path}/pocketdeck-test-${DateTime.now().microsecondsSinceEpoch}.json')),
        );

  final sent = <Msg>[];
  final iconBytes = <String, Uint8List>{};

  @override
  void send(Msg m) => sent.add(m);

  @override
  Future<Uint8List?> icon(String key) async => iconBytes[key];
}

/// Pumps [child] on the dotted ground at a phone's size.
Widget host(Widget child) => MaterialApp(builder: (_, app) => PressBuzz(child: app!), home: Scaffold(body: DotGround(child: child)));

/// The S25 Ultra on its side: 891 × 411 logical pixels.
const phoneLandscape = Size(891, 411);

/// Sizes the test screen like a phone in landscape for the rest of the test.
void useLandscapePhone(WidgetTester tester) {
  tester.view.physicalSize = phoneLandscape * tester.view.devicePixelRatio;
  addTearDown(tester.view.reset);
}

WinItem win(int hwnd, String title, {bool active = false, bool minimised = false, int? tab}) =>
    WinItem(hwnd: hwnd, title: title, exe: 'x.exe', icon: 'k$hwnd', active: active, minimised: minimised, tab: tab);

/// The deck's own pager (the pinned page has a second one inside it, for its second shortcut page).
Finder get deckPager => find.byType(PageView).first;

/// Swipes the deck sideways by [dx]. On the pinned page the first swipe may only
/// move between its two shortcut pages; the next one then carries on to the deck's
/// next page, so this swipes again if the pinned page is still showing.
Future<void> swipeDeck(WidgetTester tester, double dx) async {
  bool pinned() => find.byKey(const ValueKey('shortcuts-0')).evaluate().isNotEmpty || find.byKey(const ValueKey('shortcuts-1')).evaluate().isNotEmpty;
  final onPinned = pinned();
  await tester.fling(deckPager, Offset(dx, 0), 2000);
  await tester.pumpAndSettle();
  if (onPinned && pinned()) {
    await tester.fling(deckPager, Offset(dx, 0), 2000);
    await tester.pumpAndSettle();
  }
}
