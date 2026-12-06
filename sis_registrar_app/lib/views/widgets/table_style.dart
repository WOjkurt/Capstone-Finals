import 'package:flutter/material.dart';

/// One set of measurements for every table in the app.
///
/// These were each chosen per screen before, which is why no two tables had the same gutters and
/// why the same list read differently depending on where it was opened. They are here so a
/// change lands everywhere at once, and so a new table starts in the same place as the old ones.
///
/// The numbers are small on purpose. A table that is wider than the window has to be dragged
/// sideways, and the column that goes out of sight first is the last one -- which in nearly
/// every one of these tables is the column holding the buttons. Generous gutters are what put
/// it there.
class TableStyle {
  TableStyle._();

  /// The gap before the first column and after the last.
  static const double horizontalMargin = 16;

  /// The gap between columns.
  static const double columnSpacing = 14;

  /// For a table of mostly short values -- codes, counts, marks -- where more columns fit.
  static const double denseColumnSpacing = 10;

  static const Color headingBackground = Color(0xFFF8FAFC);

  static const TextStyle headingText = TextStyle(fontWeight: FontWeight.w700);

  static WidgetStateProperty<Color?> get headingRowColor =>
      WidgetStateProperty.all(headingBackground);
}

/// Makes every button inside [child] compact.
///
/// Row actions are the widest thing in most of these tables, and buttons at page size are what
/// pushed them past the window. Wrapping the table is deliberate: setting this button by button
/// is how the tables drifted apart in the first place.
class CompactTableButtons extends StatelessWidget {
  final Widget child;

  const CompactTableButtons({super.key, required this.child});

  static ButtonStyle get _style => TextButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        minimumSize: const Size(0, 32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      );

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(
        outlinedButtonTheme: OutlinedButtonThemeData(style: _style),
        elevatedButtonTheme: ElevatedButtonThemeData(style: _style),
        textButtonTheme: TextButtonThemeData(style: _style),
        iconButtonTheme: IconButtonThemeData(
          style: IconButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.all(4),
            minimumSize: const Size(32, 32),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
      ),
      child: child,
    );
  }
}

/// A table laid out at exactly the width it is given, so it never scrolls sideways on a normal
/// screen. Columns marked with a flex `columnWidth` share what the fixed ones leave and wrap their
/// text; give the table `dataRowMaxHeight: double.infinity` so a wrapped row can grow.
///
/// Below [minWidth] the columns would be squeezed past reading, so only then does it fall back
/// to scrolling sideways, at that width.
class FittedTable extends StatelessWidget {
  final Widget Function(BuildContext context) builder;
  final double minWidth;

  const FittedTable({super.key, required this.builder, this.minWidth = 760});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final fits = constraints.hasBoundedWidth && constraints.maxWidth >= minWidth;
        final table = SizedBox(
          width: fits ? constraints.maxWidth : minWidth,
          child: CompactTableButtons(child: builder(context)),
        );
        return fits ? table : SingleChildScrollView(scrollDirection: Axis.horizontal, child: table);
      },
    );
  }
}

/// One action a row can offer.
class RowAction {
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  /// Shown in red. For the ones that cannot be undone, or that take something away.
  final bool destructive;

  final Key? itemKey;

  const RowAction({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.destructive = false,
    this.itemKey,
  });
}

/// A row's actions: the step it is actually ready for, and the rest behind one button.
///
/// Three full-size buttons on every row is what made these tables wider than the window, and the
/// actions column is the last one -- so the buttons were the first thing to go out of sight. It
/// is also a poor way to read a list: every row shouting three choices when only one of them is
/// what happens next.
///
/// So the next step stays a button and keeps its own key, and everything else moves behind the
/// overflow. Nothing is removed; what changes is which action the row is asking for.
class RowActions extends StatelessWidget {
  /// The step this row is ready for. Null when there is nothing to put forward, and then the
  /// overflow stands alone.
  final Widget? primary;

  final List<RowAction> more;

  /// Key for the overflow button itself, so a test can open the menu.
  final Key? moreKey;

  const RowActions({super.key, this.primary, this.more = const [], this.moreKey});

  @override
  Widget build(BuildContext context) {
    final items = more.where((a) => a.onPressed != null).toList();

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ?primary,
        if (items.isNotEmpty) ...[
          if (primary != null) const SizedBox(width: 4),
          MenuAnchor(
            builder: (context, menu, _) => IconButton(
              key: moreKey,
              tooltip: 'More actions',
              onPressed: () => menu.isOpen ? menu.close() : menu.open(),
              icon: const Icon(Icons.more_vert_rounded, size: 18),
            ),
            menuChildren: [
              for (final a in items)
                MenuItemButton(
                  key: a.itemKey,
                  leadingIcon: Icon(
                    a.icon,
                    size: 18,
                    color: a.destructive ? const Color(0xFF991B1B) : null,
                  ),
                  onPressed: a.onPressed,
                  child: Text(
                    a.label,
                    style: TextStyle(
                      color: a.destructive ? const Color(0xFF991B1B) : null,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// How wide a dialog that holds a table should be.
///
/// These were hard numbers -- 760, 820, 880, 940 -- chosen when each dialog was written. A fixed
/// width cannot be right twice: on the office's monitor it leaves the screen half empty while
/// the table inside it scrolls sideways, and on a laptop it runs off the edge.
///
/// The worst case was a dialog exactly as wide as its table's minimum: 20px of padding on each
/// side then guaranteed a sideways scroll of 40px, every time, on every screen.
///
/// So: take most of the window, never less than the dialog was designed for, never more than is
/// comfortable to read across, and never wider than the window itself.
double tableDialogWidth(
  BuildContext context, {
  double preferred = 760,
  double maxWidth = 1200,
}) {
  final screen = MediaQuery.sizeOf(context).width;
  final roomy = (screen * 0.9).clamp(preferred, maxWidth);
  // 48 keeps the dialog off the edges on a window narrower than the dialog was built for.
  return roomy.clamp(320.0, screen > 368 ? screen - 48 : screen).toDouble();
}
