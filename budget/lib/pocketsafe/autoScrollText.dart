import 'package:flutter/material.dart';

/// PocketSafe: one line that slides sideways by itself when it doesn't fit (like Imaganizer), still otherwise.
class AutoScroll extends StatefulWidget {
  const AutoScroll({required this.child, this.alignment, super.key});
  final Widget child;
  final AlignmentGeometry? alignment; // set: fill the width and place text that fits there (e.g. centred tabs)
  @override
  State<AutoScroll> createState() => _AutoScrollState();
}

class _AutoScrollState extends State<AutoScroll> {
  final ScrollController controller = ScrollController();
  bool running = false;
  ValueNotifier<bool>? list; // whether the list this is in is being scrolled: sliding texts wait, they made it lag

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => loop());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    list?.removeListener(hold);
    list = Scrollable.maybeOf(context)?.position.isScrollingNotifier?..addListener(hold);
  }

  void hold() {
    if (list!.value && controller.hasClients && controller.position.isScrollingNotifier.value) controller.jumpTo(controller.offset);
  }

  @override
  void didUpdateWidget(AutoScroll old) {
    super.didUpdateWidget(old);
    WidgetsBinding.instance.addPostFrameCallback((_) => loop());
  }

  Future loop() async {
    if (running) return;
    running = true;
    while (mounted && controller.hasClients && controller.position.maxScrollExtent > 0) {
      await Future.delayed(Duration(milliseconds: 1500));
      if (!mounted || !controller.hasClients) break;
      if (list?.value == true) continue;
      final double extent = controller.position.maxScrollExtent;
      await controller.animateTo(extent, duration: Duration(milliseconds: (extent * 25).round() + 1), curve: Curves.linear);
      await Future.delayed(Duration(milliseconds: 1500));
      if (!mounted || !controller.hasClients) break;
      await controller.animateTo(0, duration: Duration(milliseconds: 400), curve: Curves.easeOut);
    }
    running = false;
  }

  @override
  void dispose() {
    list?.removeListener(hold);
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.alignment == null
      // no LayoutBuilder here: it can't answer "how wide are you?" (IntrinsicWidth parents, some popups)
      ? SingleChildScrollView(
          controller: controller,
          scrollDirection: Axis.horizontal,
          physics: NeverScrollableScrollPhysics(),
          child: widget.child,
        )
      : LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          controller: controller,
          scrollDirection: Axis.horizontal,
          physics: NeverScrollableScrollPhysics(),
          child: box.hasBoundedWidth && widget.alignment != null
              ? ConstrainedBox(
                  constraints: BoxConstraints(minWidth: box.maxWidth),
                  child: Align(alignment: widget.alignment!, widthFactor: 1, child: widget.child),
                )
              : widget.child,
        ),
      );
}
