import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';
import '../../utils/ph_addresses.dart';

/// An answer chosen from a list that is too long, or too open, for a plain dropdown: a window with
/// a search box, where the names wrap instead of being cut. When [typed] is on, an answer that is
/// not in the list can still be given, so nobody is stopped by a list that misses their barangay.
class EnrollmentPickField extends StatelessWidget {
  final String title;
  final String value;
  final Future<List<String>> Function() options;
  final bool typed;

  /// Shows a button that empties the answer.
  final bool clearable;

  /// False while another answer has to come first; [hint] then says which.
  final bool enabled;
  final String hint;
  final InputDecoration decoration;
  final String? Function() problem;
  final void Function(String? value) onChanged;
  final Key? clearKey;

  const EnrollmentPickField({
    super.key,
    required this.title,
    required this.value,
    required this.options,
    required this.decoration,
    required this.problem,
    required this.onChanged,
    this.typed = true,
    this.clearable = false,
    this.enabled = true,
    this.hint = 'Tap to choose',
    this.clearKey,
  });

  Future<void> _open(BuildContext context) async {
    final picked = await showDialog<String>(
      context: context,
      builder: (_) => _PickerWindow(title: title, value: value, options: options(), typed: typed),
    );
    if (picked != null && picked != value) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) => FormField<String>(
        validator: (_) => problem(),
        builder: (state) => InkWell(
          onTap: enabled ? () => _open(context) : null,
          child: InputDecorator(
            decoration: decoration.copyWith(
              errorText: state.errorText,
              suffixIconConstraints: enrollmentSuffixConstraints,
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (clearable && value.isNotEmpty) EnrollmentClearButton(key: clearKey, onPressed: () => onChanged(null)),
                  Icon(Icons.arrow_drop_down, color: enabled ? AppColors.textSecondary : AppColors.border),
                ],
              ),
            ),
            child: Text(
              value.isEmpty ? hint : value,
              style: TextStyle(fontSize: 15, color: value.isEmpty ? AppColors.textMuted : AppColors.textPrimary),
            ),
          ),
        ),
      );
}

/// Keeps a clear button from making its field taller than the ones without.
const enrollmentSuffixConstraints = BoxConstraints(minWidth: 24, minHeight: 24);

/// Empties an answer that is allowed to be empty.
class EnrollmentClearButton extends StatelessWidget {
  final VoidCallback onPressed;
  const EnrollmentClearButton({super.key, required this.onPressed});

  @override
  Widget build(BuildContext context) => Tooltip(
        message: 'Clear',
        child: InkResponse(
          onTap: onPressed,
          radius: 18,
          child: const SizedBox(
            width: 36,
            height: 28,
            child: Icon(Icons.close_rounded, size: 18, color: AppColors.textMuted),
          ),
        ),
      );
}

class _PickerWindow extends StatefulWidget {
  final String title;
  final String value;
  final Future<List<String>> options;
  final bool typed;

  const _PickerWindow({required this.title, required this.value, required this.options, required this.typed});

  @override
  State<_PickerWindow> createState() => _PickerWindowState();
}

class _PickerWindowState extends State<_PickerWindow> {
  /// Null while the list is still being read.
  List<(String, String)>? _options;
  String _search = '';

  @override
  void initState() {
    super.initState();
    widget.options.then(_show, onError: (_) => _show(const []));
  }

  void _show(List<String> options) {
    if (!mounted) return;
    // The answer there is now comes first, as it was written, whether or not it is in the list.
    bool now(String o) => widget.value.isNotEmpty && sameAnswer(o, widget.value);
    setState(() => _options = [
          if (widget.value.isNotEmpty) (widget.value, plainWords(widget.value).join()),
          for (final o in options)
            if (!now(o)) (o, plainWords(o).join()),
        ]);
  }

  /// What was typed, tidied, or empty.
  String get _own => _search.trim().replaceAll(RegExp(r'\s+'), ' ');

  /// The options that hold every word typed, those that start with it first.
  List<String> get _matches {
    final all = _options ?? const [];
    final words = plainWords(_search);
    if (words.isEmpty) return [for (final (name, _) in all) name];
    final whole = words.join();
    final found = all.where((o) => words.every(o.$2.contains));
    return [
      for (final (name, key) in found) if (key.startsWith(whole)) name,
      for (final (name, key) in found) if (!key.startsWith(whole)) name,
    ];
  }

  void _pick(String value) => Navigator.of(context).pop(value);

  @override
  Widget build(BuildContext context) {
    final matches = _matches;
    final own = _own;
    final offerOwn = widget.typed && own.isNotEmpty && !matches.any((m) => sameAnswer(m, own));
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 560),
        child: LayoutBuilder(
          builder: (context, box) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // A phone on its side with the keyboard up has room for the search box and little else.
              if (box.maxHeight > 240)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 8, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(widget.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                child: TextField(
                  key: const ValueKey('picker_search'),
                  // On a phone the keyboard would cover the list before anyone has seen it.
                  autofocus: MediaQuery.sizeOf(context).width >= 700,
                  decoration: InputDecoration(
                    // In line with the icon.
                    contentPadding: const EdgeInsets.symmetric(vertical: 14),
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    hintText: widget.typed ? 'Search or type' : 'Search',
                  ),
                  onChanged: (v) => setState(() => _search = v),
                  // Enter takes the answer only when there is no doubt which one is meant.
                  onSubmitted: (_) {
                    if (own.isEmpty) return;
                    final exact = matches.where((m) => sameAnswer(m, own));
                    if (exact.isNotEmpty) {
                      _pick(exact.first);
                    } else if (matches.length == 1) {
                      _pick(matches.single);
                    } else if (matches.isEmpty && offerOwn) {
                      _pick(own);
                    }
                  },
                ),
              ),
              const Divider(height: 1, color: AppColors.border),
              Expanded(
                child: _options == null
                    ? const Center(child: CircularProgressIndicator())
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        itemCount: matches.length + (offerOwn ? 1 : 0),
                        itemBuilder: (context, i) => i < matches.length
                            ? _row(matches[i], key: ValueKey('pick:${matches[i]}'), value: matches[i])
                            : _row('Use "$own"', key: const ValueKey('pick_typed'), value: own),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(String text, {required Key key, required String value}) {
    final chosen = widget.value.isNotEmpty && sameAnswer(value, widget.value);
    return InkWell(
      key: key,
      onTap: () => _pick(value),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
        child: Row(
          children: [
            Expanded(
              child: Text(text,
                  style: TextStyle(fontSize: 15, fontWeight: chosen ? FontWeight.w700 : FontWeight.w400)),
            ),
            if (chosen) const Icon(Icons.check_rounded, size: 18, color: AppColors.primary),
          ],
        ),
      ),
    );
  }
}
