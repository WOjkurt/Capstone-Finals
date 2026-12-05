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

/// A table that fills the width it is given and scrolls sideways only when it truly cannot fit.
///
/// The `ConstrainedBox` is what makes a short table stretch instead of huddling at the left. The
/// scroll view underneath is a last resort for a narrow window, not the normal way to read the
/// table -- which is why the measurements above matter more than it does.
class FittedTable extends StatelessWidget {
  final Widget Function(BuildContext context) builder;

  const FittedTable({super.key, required this.builder});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: constraints.maxWidth),
          child: CompactTableButtons(child: builder(context)),
        ),
      ),
    );
  }
}
