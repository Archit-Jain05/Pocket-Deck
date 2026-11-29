import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/game_switch.dart';

void main() {
  test('switches to stats and back', () {
    final g = GameSwitch();
    expect(g.started(current: 0, statsIndex: 2), 2);
    expect(g.ended(current: 2), 0);
  });

  test('landing on the stats page itself is not a move', () {
    final g = GameSwitch();
    g.started(current: 0, statsIndex: 2);
    g.userMoved(2);
    expect(g.ended(current: 2), 0);
  });

  test('does not jump back if you moved meanwhile', () {
    final g = GameSwitch();
    g.started(current: 0, statsIndex: 2);
    g.userMoved(1);
    expect(g.ended(current: 1), isNull);
  });

  test('no stats page means no switch', () {
    final g = GameSwitch();
    expect(g.started(current: 0, statsIndex: -1), isNull);
    expect(g.ended(current: 0), isNull);
  });

  test('already on stats does nothing', () {
    final g = GameSwitch();
    expect(g.started(current: 2, statsIndex: 2), isNull);
    expect(g.ended(current: 2), isNull);
  });

  test('an end without a start does nothing', () {
    expect(GameSwitch().ended(current: 1), isNull);
  });
}
