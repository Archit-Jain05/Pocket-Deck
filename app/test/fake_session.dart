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
