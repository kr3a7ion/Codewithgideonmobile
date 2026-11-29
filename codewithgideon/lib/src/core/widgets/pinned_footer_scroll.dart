import 'package:flutter/material.dart';

/// Marks where a screen's footer (its main button) begins in
/// [PinnedFooterScroll.children].
class FooterStart extends StatelessWidget {
  const FooterStart({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// A scrolling column whose footer sits at the bottom of the screen when the
/// content is shorter than the screen, and scrolls with it when longer.
class PinnedFooterScroll extends StatelessWidget {
  const PinnedFooterScroll({
    super.key,
    required this.padding,
    required this.children,
    this.crossAxisAlignment = CrossAxisAlignment.stretch,
  });

  final EdgeInsets padding;
  final List<Widget> children;
  final CrossAxisAlignment crossAxisAlignment;

  @override
  Widget build(BuildContext context) {
    final split = children.indexWhere((child) => child is FooterStart);
    final body = split < 0 ? children : children.sublist(0, split);
    final footer = split < 0 ? const <Widget>[] : children.sublist(split + 1);
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      slivers: [
        SliverPadding(
          padding: padding,
          sliver: SliverFillRemaining(
            hasScrollBody: false,
            child: Column(
              crossAxisAlignment: crossAxisAlignment,
              children: [...body, const Spacer(), ...footer],
            ),
          ),
        ),
      ],
    );
  }
}
