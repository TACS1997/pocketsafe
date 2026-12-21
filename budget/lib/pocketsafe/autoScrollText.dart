import 'package:flutter/material.dart';

/// PocketSafe: one line that slides sideways by itself when it doesn't fit (like Imaganizer), still otherwise.
class AutoScroll extends StatefulWidget {
  const AutoScroll({required this.child, super.key});
  final Widget child;
  @override
  State<AutoScroll> createState() => _AutoScrollState();
}

class _AutoScrollState extends State<AutoScroll> {
  final ScrollController controller = ScrollController();
  bool running = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => loop());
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
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        controller: controller,
        scrollDirection: Axis.horizontal,
        physics: NeverScrollableScrollPhysics(),
        child: widget.child,
      );
}
