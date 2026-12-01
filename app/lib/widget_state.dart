import 'package:flutter/foundation.dart';

import 'protocol/msg.dart';

/// What the laptop last said for the widget pages, kept in the session so it
/// shows at once on swiping back.
class WidgetState {
  final ai = ValueNotifier<AiLimits?>(null);
  final batteries = ValueNotifier<Batteries?>(null);
  final todo = ValueNotifier<TodoState?>(null);
  final claude = ValueNotifier<ClaudeState?>(null);
  final github = ValueNotifier<GitHubState?>(null);

  /// The last thing the laptop turned down.
  final error = ValueNotifier<ErrorMsg?>(null);

  /// The To Do list picked on the phone (null: the default list).
  final todoList = ValueNotifier<String?>(null);

  /// How many pages of each widget are on screen.
  final showing = <String, int>{};

  void take(Msg m) {
    switch (m) {
      case AiLimits():
        ai.value = m;
      case Batteries():
        batteries.value = m;
      case TodoState():
        todo.value = m;
      case ClaudeState():
        claude.value = m;
      case GitHubState():
        github.value = m;
      case ErrorMsg():
        error.value = m;
      default:
        break;
    }
  }
}
