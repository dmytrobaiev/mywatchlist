import 'package:flutter/material.dart';

class SliverWrapper extends StatelessWidget {
  final Widget child;
  const SliverWrapper(this.child, {super.key});

  @override
  Widget build(BuildContext context) {
    return SliverList(
      delegate: SliverChildListDelegate([child]),
    );
  }
}

class CustomScrollWrapper extends StatelessWidget {
  final List<Widget> slivers;
  final bool shrink;
  final Axis scrollDirection;
  const CustomScrollWrapper(this.slivers,
      {super.key, this.shrink = false, this.scrollDirection = Axis.vertical});

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      shrinkWrap: shrink,
      physics: shrink ? const NeverScrollableScrollPhysics() : null,
      slivers: slivers,
      scrollDirection: scrollDirection,
    );
  }
}
