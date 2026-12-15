import 'package:flutter/material.dart';
import '../../models/setup_models.dart';
import '../../theme/app_theme.dart';

/// The one set of sizes every page uses, so tabs stop drifting apart: each page used to pick
/// its own padding, font sizes and container shapes.
class Space {
  const Space._();

  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;

  /// Left and right edge of every page's content, header included.
  static const double page = 24;

  /// Height of every filter control, search box and button on a filter bar.
  static const double control = 44;
}

class AppText {
  const AppText._();

  static const pageTitle = TextStyle(
    fontSize: 22,
    fontWeight: FontWeight.w700,
    color: AppColors.textPrimary,
    letterSpacing: -0.3,
  );
  static const section = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w700,
    color: AppColors.textPrimary,
  );
  static const rowTitle = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w700,
    color: AppColors.textPrimary,
  );
  static const body = TextStyle(fontSize: 14, color: AppColors.textPrimary);
  static const meta = TextStyle(fontSize: 13, color: AppColors.textSecondary);
  static const metaStrong = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );
}

/// The white bordered box every list row and panel sits in.
class AppCard extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final Color color;
  final Color borderColor;

  const AppCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: Space.lg, vertical: 14),
    this.color = Colors.white,
    this.borderColor = AppColors.border,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// The row of filters under a page header. Every control in it is [Space.control] tall.
class FilterBar extends StatelessWidget {
  final List<Widget> children;

  const FilterBar({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.page, Space.lg, Space.page, Space.md),
      child: Wrap(
        spacing: Space.md,
        runSpacing: Space.md,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: children,
      ),
    );
  }
}

/// A labelled filter dropdown, the same size and look on every page.
class FilterDropdown<T> extends StatelessWidget {
  final String label;
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;
  final double width;

  const FilterDropdown({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.width = 200,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: Space.control,
      child: DropdownButtonFormField<T>(
        // Keyed by value so a change from outside (a reset, a refresh) is drawn; the field
        // otherwise keeps the value it started with.
        key: ValueKey('${key ?? label}_$value'),
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        style: AppText.body,
        items: [
          for (final (v, text) in options)
            DropdownMenuItem<T>(
              value: v,
              child: Text(text, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) => onChanged(v as T),
      ),
    );
  }
}

/// The search box on a filter bar. Filters as you type; the clear button appears once there
/// is something to clear.
class SearchBox extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final double width;

  const SearchBox({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.width = 320,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: Space.control,
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) => TextField(
          controller: controller,
          onChanged: onChanged,
          style: AppText.body,
          decoration: InputDecoration(
            hintText: hint,
            prefixIcon: const Icon(Icons.search_rounded, size: 20),
            suffixIcon: value.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear',
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () {
                      controller.clear();
                      onChanged('');
                    },
                  ),
          ),
        ),
      ),
    );
  }
}

/// The term picker. It is the control that changes what every list on a page means, and staff
/// missed the plain dropdown it replaced, so it is tinted, says "Term", and shows its arrow.
class TermPicker extends StatelessWidget {
  final List<AcademicTermModel> terms;
  final String? selectedTermId;
  final ValueChanged<String> onChanged;
  final double width;

  const TermPicker({
    super.key,
    required this.terms,
    required this.selectedTermId,
    required this.onChanged,
    this.width = 260,
  });

  static String labelFor(AcademicTermModel t) =>
      t.isActive ? '${t.label} · current' : t.label;

  @override
  Widget build(BuildContext context) {
    final value = terms.any((t) => t.termId == selectedTermId) ? selectedTermId : null;
    return Container(
      width: width,
      height: Space.control,
      padding: const EdgeInsets.only(left: Space.md, right: Space.sm),
      decoration: BoxDecoration(
        color: AppColors.primaryLight,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          const Icon(Icons.calendar_month_rounded, size: 18, color: AppColors.primary),
          const SizedBox(width: Space.sm),
          Expanded(
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                key: key == null ? const ValueKey('term_picker') : null,
                value: value,
                isExpanded: true,
                hint: const Text('Choose a term', style: AppText.meta),
                icon: const Icon(Icons.keyboard_arrow_down_rounded,
                    color: AppColors.primary, size: 22),
                borderRadius: BorderRadius.circular(8),
                selectedItemBuilder: (_) => [
                  for (final t in terms)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text.rich(
                        TextSpan(children: [
                          const TextSpan(
                            text: 'Term  ',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primary,
                            ),
                          ),
                          TextSpan(
                            text: labelFor(t),
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primaryDark,
                            ),
                          ),
                        ]),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                items: [
                  for (final t in terms)
                    DropdownMenuItem<String>(
                      value: t.termId,
                      child: Text(labelFor(t), style: AppText.body),
                    ),
                ],
                onChanged: (v) {
                  if (v != null && v != selectedTermId) onChanged(v);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A count shown at the end of a filter bar, e.g. "42 students".
class CountLabel extends StatelessWidget {
  final String text;

  const CountLabel(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: Space.control,
      alignment: Alignment.center,
      child: Text(text, style: AppText.metaStrong),
    );
  }
}

/// What a list shows when there is nothing in it.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String message;
  final Color? color;

  const EmptyState({super.key, required this.icon, required this.message, this.color});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: color ?? AppColors.textMuted),
            const SizedBox(height: Space.md),
            Text(
              message,
              textAlign: TextAlign.center,
              style: AppText.meta.copyWith(color: color),
            ),
          ],
        ),
      ),
    );
  }
}

/// A small heading over a group of rows, with its count.
class SectionLabel extends StatelessWidget {
  final String text;
  final int? count;

  const SectionLabel(this.text, {super.key, this.count});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.sm),
      child: Text(count == null ? text : '$text ($count)', style: AppText.section),
    );
  }
}

/// Program, year level and LRN in one grey line, skipping whatever is missing.
String detailsLine(List<String?> parts) =>
    parts.where((p) => p != null && p.isNotEmpty).cast<String>().join(' · ');
