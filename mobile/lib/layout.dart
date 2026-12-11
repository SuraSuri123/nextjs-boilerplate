import 'package:material_ui/material_ui.dart';

/// Screen-size rules, in logical pixels, shared by every screen:
///   phone        under 600 wide   bottom tabs, cart in a sheet
///   tablet/side  600 and up       tabs down the left side
///   split        900 and up       selling: product grid and cart side by side
///                                 (screen width, side tabs included)
const railFrom = 600.0;
const splitFrom = 900.0;

/// Lists and forms read badly when a line runs 1000px from the name to the
/// number: keep them to this width, centred.
const readableWidth = 760.0;

bool useRail(BuildContext context) => MediaQuery.sizeOf(context).width >= railFrom;

/// Centres [child] at [readableWidth] on wide screens; does nothing on phones.
class Readable extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  const Readable({super.key, required this.child, this.maxWidth = readableWidth});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (_, c) {
        if (c.maxWidth <= maxWidth + 32) return child;
        return Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: child,
          ),
        );
      },
    );
  }
}
