import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../blocs/clearance_bloc.dart';
import 'promotion_view.dart';
import 'widgets/page_header.dart';
import 'widgets/credits_import_dialog.dart';
import 'records_check_view.dart';
import 'widgets/emails_import_dialog.dart';
import 'widgets/forms_import_dialog.dart';
import 'widgets/records_import_dialog.dart';
import 'widgets/student_filter_bar.dart';
import 'widgets/student_profile_panel.dart';
import 'widgets/status_badge.dart';
import 'widgets/edit_lrn_dialog.dart';
import '../injection.dart';
import '../models/grading_models.dart';
import '../models/setup_models.dart';
import '../repositories/enrollment_repository.dart';
import '../repositories/grading_repository.dart';
import '../utils/csv.dart';
import '../utils/error_handler.dart';
import '../utils/file_download.dart';
import '../utils/student_export.dart';
import '../utils/students_pdf.dart';
import '../services/current_term.dart';
import '../theme/app_theme.dart';

class ClearanceView extends StatefulWidget {
  /// Focus for the search box, so Ctrl+K anywhere in the app can put the cursor here.
  final FocusNode? searchFocus;

  const ClearanceView({super.key, this.searchFocus});

  @override
  State<ClearanceView> createState() => _ClearanceViewState();
}

class _ClearanceViewState extends State<ClearanceView> {
  final _searchController = TextEditingController();

  /// For the program filter. Empty until it loads, which just means that one dropdown offers
  /// nothing but "Any" -- the other filters still work.
  List<AcademicProgramModel> _programs = [];

  @override
  void initState() {
    super.initState();
    final bloc = context.read<ClearanceBloc>();
    if (bloc.state is ClearanceInitial) {
      bloc.add(SearchStudentsEvent(''));
    }
    _loadPrograms();
  }

  Future<void> _loadPrograms() async {
    try {
      final list = await getIt<AcademicSetupRepository>().getPrograms();
      if (mounted) setState(() => _programs = list);
    } catch (_) {
      // A filter that cannot offer programs is a smaller problem than a page that will not open.
    }
  }

  bool _exporting = false;

  /// What the list was narrowed to, in words, for the heading of the CSV's sibling PDF and for
  /// the office to read later. "Everyone" when nothing is set, so the page never prints a list
  /// whose scope is left to the reader to guess.
  String _scopeNote(ClearanceStateData data) {
    final parts = <String>[];
    if (data.searchQuery.trim().isNotEmpty) parts.add('matching "${data.searchQuery.trim()}"');
    if (data.filterProgramId != null) {
      final p = _programs.where((p) => p.programId == data.filterProgramId);
      parts.add(p.isEmpty ? 'one program' : p.first.programCode);
    }
    if (data.filterYearLevel != null) parts.add('year ${data.filterYearLevel}');
    if (data.filterStanding != null) parts.add(data.filterStanding!.toLowerCase());
    if (data.missingLrnOnly) parts.add('missing LRN');
    return parts.isEmpty ? 'everyone' : parts.join(', ');
  }

  /// Re-asks the API for the same filters without the search panel's 20-row cap. The rows on
  /// screen are a page, not the answer -- exporting what is displayed would quietly cut the list
  /// off at 20 and look complete.
  Future<List<UserSearchResultModel>?> _loadForExport(ClearanceStateData data) async {
    try {
      final rows = await getIt<UserSearchRepository>().search(
        query: data.searchQuery,
        role: 5,
        missingLrn: data.missingLrnOnly ? true : null,
        programId: data.filterProgramId,
        yearLevel: data.filterYearLevel,
        standing: data.filterStanding,
        limit: 2000,
      );
      if (rows.isEmpty) {
        _toast('No students to export.');
        return null;
      }
      return rows;
    } catch (e, st) {
      _toast('Could not export. ${getFriendlyErrorMessage(e, st)}', isError: true);
      return null;
    }
  }

  void _toast(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: isError ? AppColors.error : null,
      behavior: SnackBarBehavior.floating,
    ));
  }

  Future<void> _exportCsv(ClearanceStateData data) async {
    setState(() => _exporting = true);
    try {
      final rows = await _loadForExport(data);
      if (rows == null) return;
      downloadFile(
        buildCsv(studentCsvHeaders, rows.map(studentCsvRow).toList()),
        'students.csv',
        'text/csv',
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _printList(ClearanceStateData data) async {
    setState(() => _exporting = true);
    try {
      final rows = await _loadForExport(data);
      if (rows == null) return;
      await printStudentList(students: rows, scopeNote: _scopeNote(data));
    } catch (e) {
      _toast('Could not print. ${getFriendlyErrorMessage(e)}', isError: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.scaffoldBg,
      body: BlocConsumer<ClearanceBloc, ClearanceState>(
        listener: (context, state) {
          if (state is ClearanceStateData) {
            // Nothing is written back into the search box here. The query in the state is the
            // one that was sent to the server, so by the time results arrive it is a few letters
            // behind what has been typed; copying it back used to wipe those letters.
            if (state.successMessage != null) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(state.successMessage!),
                  backgroundColor: AppColors.success,
                  behavior: SnackBarBehavior.floating,
                ),
              );
            } else if (state.errorMessage != null) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(state.errorMessage!),
                  backgroundColor: AppColors.error,
                  behavior: SnackBarBehavior.floating,
                ),
              );
            }
          }
        },
        builder: (context, state) {
          final data = state is ClearanceStateData ? state : ClearanceStateData();

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Students',
                // Used once a year, so it lives here instead of in the menu.
                action: Wrap(spacing: 8, runSpacing: 8, children: [
                  MenuAnchor(
                    builder: (context, menu, _) => OutlinedButton(
                      key: const ValueKey('open_import_menu'),
                      onPressed: () => menu.isOpen ? menu.close() : menu.open(),
                      child: const Text('Import'),
                    ),
                    menuChildren: [
                      MenuItemButton(
                        key: const ValueKey('open_records_import_button'),
                        leadingIcon: const Icon(Icons.table_view_outlined, size: 18),
                        onPressed: () async {
                          final bloc = context.read<ClearanceBloc>();
                          if (await RecordsImportDialog.show(context) == true) {
                            _searchController.clear();
                            bloc.add(SearchStudentsEvent(''));
                          }
                        },
                        child: const Text('Students and grades (Excel)'),
                      ),
                      MenuItemButton(
                        key: const ValueKey('open_credits_import_button'),
                        leadingIcon: const Icon(Icons.playlist_add_check_rounded, size: 18),
                        onPressed: () => CreditsImportDialog.show(context),
                        child: const Text('Credited subjects'),
                      ),
                      MenuItemButton(
                        key: const ValueKey('open_forms_import_button'),
                        leadingIcon: const Icon(Icons.assignment_ind_outlined, size: 18),
                        onPressed: () => FormsImportDialog.show(context),
                        child: const Text('Enrollment forms (Google Form)'),
                      ),
                      MenuItemButton(
                        key: const ValueKey('open_emails_import_button'),
                        leadingIcon: const Icon(Icons.alternate_email_rounded, size: 18),
                        onPressed: () => EmailsImportDialog.show(context),
                        child: const Text('School emails (from IT)'),
                      ),
                    ],
                  ),
                  // One menu, not two buttons: this header already carries Import, Records
                  // check and the term picker, and two more buttons overflow it on a laptop.
                  // Both exports send what the FILTERS say, not the at-most-20 rows on screen.
                  MenuAnchor(
                    builder: (context, menu, _) => OutlinedButton(
                      key: const ValueKey('open_export_menu'),
                      onPressed: _exporting ? null : () => menu.isOpen ? menu.close() : menu.open(),
                      child: _exporting
                          ? const SizedBox(
                              width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Text('Export'),
                    ),
                    menuChildren: [
                      MenuItemButton(
                        key: const ValueKey('export_students_csv'),
                        leadingIcon: const Icon(Icons.table_view_outlined, size: 18),
                        onPressed: () => _exportCsv(data),
                        child: const Text('Spreadsheet (CSV)'),
                      ),
                      MenuItemButton(
                        key: const ValueKey('print_students_list'),
                        leadingIcon: const Icon(Icons.print_outlined, size: 18),
                        onPressed: () => _printList(data),
                        child: const Text('Printable list (PDF)'),
                      ),
                    ],
                  ),
                  OutlinedButton(
                    key: const ValueKey('open_records_check_button'),
                    onPressed: () {
                      final bloc = context.read<ClearanceBloc>();
                      Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (routeContext) => RecordsCheckView(
                          onBack: () => Navigator.of(routeContext).pop(),
                          onOpen: (student) {
                            Navigator.of(routeContext).pop();
                            bloc.add(SelectStudentEvent(student));
                          },
                        ),
                      ));
                    },
                    child: const Text('Records check'),
                  ),
                  OutlinedButton(
                    key: const ValueKey('open_promotion_button'),
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (routeContext) => PromotionView(onBack: () => Navigator.of(routeContext).pop()),
                    )),
                    child: const Text('End-of-year promotion'),
                  ),
                ]),
                onRefresh: () {
                  _searchController.clear();
                  context.read<ClearanceBloc>().add(SearchStudentsEvent(''));
                  CurrentTermScope.maybeOf(context)?.load(force: true);
                },
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final searchWidth = constraints.maxWidth < 900
                          ? (constraints.maxWidth * 0.35).clamp(240.0, 300.0)
                          : 300.0;
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Left Column: Student Search & Selection (compact width for search list)
                          SizedBox(
                            width: searchWidth,
                            child: _buildStudentSearchPanel(context, data),
                          ),
                          const SizedBox(width: 20),
                          // Right Column: Clearance History & Toggle (fills remaining width)
                          Expanded(
                            child: _buildClearanceDetailPanel(context, data),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildStudentSearchPanel(BuildContext context, ClearanceStateData data) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Search Input Header
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Find a student',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _searchController,
                  focusNode: widget.searchFocus,
                  onChanged: (val) {
                    context.read<ClearanceBloc>().add(SearchStudentsEvent(val));
                  },
                  decoration: InputDecoration(
                    hintText: 'Search by name, email, LRN or student ID...',
                    hintStyle:
                        TextStyle(color: Colors.grey.shade400, fontSize: 13),
                    prefixIcon:
                        const Icon(Icons.search, size: 20, color: Color(0xFF64748B)),
                    suffixIcon: data.isSearching
                        ? const Center(
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          )
                        : (_searchController.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 18),
                                onPressed: () {
                                  _searchController.clear();
                                  context
                                      .read<ClearanceBloc>()
                                      .add(SearchStudentsEvent(''));
                                },
                              )
                            : null),
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                StudentFilterBar(
                  programId: data.filterProgramId,
                  yearLevel: data.filterYearLevel,
                  standing: data.filterStanding,
                  programs: _programs,
                  onProgramChanged: (v) => context.read<ClearanceBloc>().add(
                      SetStudentFiltersEvent(programId: v, clearProgramId: v == null)),
                  onYearLevelChanged: (v) => context.read<ClearanceBloc>().add(
                      SetStudentFiltersEvent(yearLevel: v, clearYearLevel: v == null)),
                  onStandingChanged: (v) => context.read<ClearanceBloc>().add(
                      SetStudentFiltersEvent(standing: v, clearStanding: v == null)),
                  onClearAll: () => context.read<ClearanceBloc>().add(SetStudentFiltersEvent(
                        clearProgramId: true,
                        clearYearLevel: true,
                        clearStanding: true,
                      )),
                ),
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilterChip(
                    label: const Text('Missing LRN only', style: TextStyle(fontSize: 12)),
                    selected: data.missingLrnOnly,
                    onSelected: (selected) {
                      context
                          .read<ClearanceBloc>()
                          .add(ToggleMissingLrnFilterEvent(selected));
                    },
                    selectedColor: const Color(0xFFFEF3C7),
                    checkmarkColor: const Color(0xFFD97706),
                    labelStyle: TextStyle(
                      color: data.missingLrnOnly
                          ? const Color(0xFFB45309)
                          : const Color(0xFF475569),
                      fontWeight:
                          data.missingLrnOnly ? FontWeight.w700 : FontWeight.w500,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                      side: BorderSide(
                        color: data.missingLrnOnly
                            ? const Color(0xFFF59E0B)
                            : const Color(0xFFCBD5E1),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFE2E8F0)),
          // Student List
          Expanded(
            child: data.searchResults.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        data.isSearching
                            ? 'Searching students...'
                            : data.searchQuery.trim().isEmpty
                                ? (data.activeFilterCount == 0
                                    ? 'Type a name, email, LRN or student ID to find a student.'
                                    : 'No students match these filters.')
                                : 'No students found matching "${data.searchQuery}"'
                                    '${data.activeFilterCount == 0 ? '.' : ' with these filters.'}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Color(0xFF64748B)),
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: data.searchResults.length,
                    separatorBuilder: (ctx, i) =>
                        const Divider(height: 1, color: Color(0xFFF1F5F9)),
                    itemBuilder: (ctx, i) {
                      final s = data.searchResults[i];
                      final isSelected =
                          data.selectedStudent?.userId == s.userId;

                      return ListTile(
                        selected: isSelected,
                        selectedTileColor: const Color(0xFFEFF6FF),
                        onTap: () {
                          context
                              .read<ClearanceBloc>()
                              .add(SelectStudentEvent(s));
                        },
                        leading: SizedBox(
                          width: 40,
                          height: 40,
                          child: CircleAvatar(
                            backgroundColor: isSelected
                                ? AppColors.primary
                                : const Color(0xFFE2E8F0),
                            foregroundColor: isSelected
                                ? Colors.white
                                : const Color(0xFF334155),
                            child: Text(
                              s.firstname.isNotEmpty
                                  ? s.firstname[0].toUpperCase()
                                  : 'S',
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                        title: Text(
                          s.fullName.isNotEmpty ? s.fullName : 'Unnamed Student',
                          style: TextStyle(
                            fontWeight: isSelected
                                ? FontWeight.w700
                                : FontWeight.w600,
                            color: isSelected
                                ? AppColors.primary
                                : AppColors.textPrimary,
                          ),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.email,
                              style: const TextStyle(fontSize: 12),
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            ),
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                if (s.programCode != null && s.programCode!.isNotEmpty)
                                  Flexible(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: AppColors.primaryLight,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        s.programCode!,
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: AppColors.primaryDark,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                        maxLines: 1,
                                      ),
                                    ),
                                  ),
                                if (s.yearLevel != null) ...[
                                  const SizedBox(width: 6),
                                  Text(
                                    'Year ${s.yearLevel}',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                ],
                                // Only when they are NOT still studying: every row saying
                                // "Studying" would be noise, while a graduate or a student who
                                // left needs to be obvious whether or not a filter is on.
                                if (s.standing != 'Studying') ...[
                                  const SizedBox(width: 6),
                                  // Flexible, so a narrow list cuts the tag instead of
                                  // overflowing the row.
                                  Flexible(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: s.standing == 'Graduated'
                                            ? const Color(0xFFDCFCE7)
                                            : const Color(0xFFFEE2E2),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        s.standing,
                                        overflow: TextOverflow.ellipsis,
                                        maxLines: 1,
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: s.standing == 'Graduated'
                                              ? const Color(0xFF15803D)
                                              : const Color(0xFFB91C1C),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                if (s.hasLrn == false)
                                  StatusBadge.noLrn(
                                    onTap: () {
                                      EditLrnDialog.showForStudent(
                                        context,
                                        userId: s.userId,
                                        studentName: s.fullName,
                                        currentLrn: s.lrn,
                                        onSaved: (newLrn) {
                                          context
                                              .read<ClearanceBloc>()
                                              .add(StudentLrnUpdatedEvent(s.userId, newLrn));
                                        },
                                      );
                                    },
                                  )
                                else if (s.lrn != null && s.lrn!.isNotEmpty)
                                  Flexible(
                                    child: Text(
                                      'LRN: ${s.lrn}',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFF64748B),
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                        trailing: const Icon(Icons.arrow_forward_ios_rounded,
                            size: 14, color: Color(0xFF94A3B8)),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildClearanceDetailPanel(
      BuildContext context, ClearanceStateData data) {
    if (data.selectedStudent == null) {
      return Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.person_search_rounded,
                  size: 56, color: Color(0xFFCBD5E1)),
              SizedBox(height: 16),
              Text(
                'Choose a student',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF334155),
                ),
              ),
              SizedBox(height: 6),
              Text(
                'Search on the left, then pick a student to see their study load, grades, curriculum progress and history.',
                style: TextStyle(color: Color(0xFF64748B)),
              ),
            ],
          ),
        ),
      );
    }

    return StudentProfilePanel(data: data);
  }
}
