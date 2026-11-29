import 'package:flutter/material.dart';

import '../look/look.dart';
import '../session.dart';

/// The deck: pages you swipe between, with dots showing where you are.
class DeckView extends StatefulWidget {
  const DeckView({super.key, required this.session, required this.pages});
  final Session session;
  final List<Widget> pages;

  @override
  State<DeckView> createState() => DeckViewState();
}

class DeckViewState extends State<DeckView> {
  final _controller = PageController();
  final page = ValueNotifier(0);

  /// Moves to a page without the user swiping (the game switch uses this).
  void jumpTo(int index) {
    if (index < 0 || index >= widget.pages.length || !_controller.hasClients) return;
    _controller.animateToPage(index, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
  }

  @override
  void dispose() {
    _controller.dispose();
    page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Stack(children: [
          PageView(
            controller: _controller,
            onPageChanged: (i) => page.value = i,
            children: widget.pages,
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 16,
            child: IgnorePointer(
              child: ValueListenableBuilder(
                valueListenable: page,
                builder: (context, at, _) => Row(mainAxisAlignment: MainAxisAlignment.center, spacing: 8, children: [
                  for (var i = 0; i < widget.pages.length; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width: i == at ? 16 : 8,
                      height: 8,
                      decoration: BoxDecoration(color: i == at ? C.text : C.muted.withValues(alpha: 0.4), borderRadius: BorderRadius.circular(4)),
                    ),
                ]),
              ),
            ),
          ),
        ]),
      );
}
