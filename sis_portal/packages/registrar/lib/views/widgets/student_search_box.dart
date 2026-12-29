import 'package:flutter/material.dart';
import '../../models/grading_models.dart';
import '../../repositories/grading_repository.dart';
import '../../theme/app_theme.dart';
import '../../utils/error_handler.dart';

/// Find one student by name, student ID or email, then act on them.
///
/// Shared by the pages that are about one person at a time (Grade Certification, Residency), so
/// the search reads and behaves the same wherever the Registrar meets it. [keyPrefix] keeps each
/// page's keys its own: `<prefix>_search`, `<prefix>_search_button`, `<prefix>_result_<id>`.
class StudentSearchBox extends StatefulWidget {
  final UserSearchRepository repository;
  final String keyPrefix;
  final String actionLabel;
  final IconData actionIcon;
  final Key Function(String userId) actionKey;
  final void Function(UserSearchResultModel student) onPick;

  /// The student currently open, whose row is marked so the list shows where you are.
  final String? selectedUserId;

  const StudentSearchBox({
    super.key,
    required this.repository,
    required this.keyPrefix,
    required this.actionLabel,
    required this.actionIcon,
    required this.actionKey,
    required this.onPick,
    this.selectedUserId,
  });

  @override
  State<StudentSearchBox> createState() => _StudentSearchBoxState();
}

class _StudentSearchBoxState extends State<StudentSearchBox> {
  final _search = TextEditingController();
  List<UserSearchResultModel> _results = const [];
  String? _error;
  bool _searching = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _runSearch() async {
    final q = _search.text.trim();
    if (q.isEmpty) {
      setState(() {
        _results = const [];
        _error = null;
      });
      return;
    }
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final found = await widget.repository.search(query: q, role: 5);
      if (!mounted) return;
      setState(() => _results = found);
    } catch (e) {
      if (mounted) {
        setState(() {
          _results = const [];
          _error = getFriendlyErrorMessage(e);
        });
      }
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.keyPrefix;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: ValueKey('${p}_search'),
                  controller: _search,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _runSearch(),
                  decoration: const InputDecoration(
                    isDense: true,
                    prefixIcon: Icon(Icons.search_rounded, size: 20),
                    hintText: 'Student name, student ID or email',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton(
                key: ValueKey('${p}_search_button'),
                onPressed: _searching ? null : _runSearch,
                child: const Text('Search'),
              ),
            ],
          ),
          if (_searching) ...[
            const SizedBox(height: 16),
            const Center(
              child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: AppColors.error)),
          ],
          if (!_searching && _error == null && _results.isEmpty && _search.text.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('No student matched that.', style: TextStyle(color: AppColors.textSecondary)),
          ],
          for (final s in _results) ...[
            const Divider(height: 20, color: AppColors.borderSubtle),
            Row(
              key: ValueKey('${p}_result_${s.userId}'),
              children: [
                if (s.userId == widget.selectedUserId)
                  const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: Icon(Icons.chevron_right_rounded, color: AppColors.primary),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.fullName,
                          style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                      Text(
                        [
                          if (s.studentId?.isNotEmpty == true) s.studentId!,
                          if (s.programCode?.isNotEmpty == true) s.programCode!,
                          if (s.yearLevel != null) 'Year ${s.yearLevel}',
                        ].join(' · '),
                        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                OutlinedButton.icon(
                  key: widget.actionKey(s.userId),
                  onPressed: () => widget.onPick(s),
                  icon: Icon(widget.actionIcon, size: 18),
                  label: Text(widget.actionLabel),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
