/// When a game starts, go to the stats page; when it ends, go back to where
/// you were, unless you've moved since.
class GameSwitch {
  int? _back, _target;
  var _moved = false;

  /// The page to go to, or null (no stats page, or already there).
  int? started({required int current, required int statsIndex}) {
    _back = _target = null;
    if (statsIndex < 0 || current == statsIndex) return null;
    _back = current;
    _target = statsIndex;
    _moved = false;
    return statsIndex;
  }

  /// Every page change. Arriving on the stats page because of the switch isn't a move.
  void userMoved(int page) {
    if (_back != null && page != _target) _moved = true;
  }

  /// Pages came or went around the ones remembered: [to] says where each is now.
  void remap(int? Function(int) to) {
    if (_back case final b?) _back = to(b);
    if (_target case final t?) _target = to(t);
  }

  /// The page to go back to, or null.
  int? ended({required int current}) {
    final back = _moved ? null : _back;
    _back = _target = null;
    return back;
  }
}
