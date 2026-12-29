import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../blocs/applications_bloc.dart';
import '../injection.dart';
import '../models/document_models.dart';
import '../repositories/class_repository.dart';
import '../repositories/document_repository.dart';
import '../repositories/enrollment_repository.dart';
import '../utils/error_handler.dart';
import '../utils/study_load_pdf.dart' show StudyLoadPrintData, buildStudyLoadPdf, loadSchoolLogo, printPdf;
import '../models/enrollment_models.dart';
import '../models/setup_models.dart';
import '../theme/app_theme.dart';
import 'widgets/enrollment_filter_bar.dart';
import 'widgets/load_failed.dart';
import 'widgets/page_header.dart';
import 'widgets/status_badge.dart';
import 'widgets/edit_lrn_dialog.dart';
import 'widgets/edit_school_email_dialog.dart';
import '../utils/csv.dart';
import '../utils/enrollment_export.dart';
import '../utils/enrollment_pdf.dart';
import '../utils/file_download.dart';
import '../utils/formatters.dart';
import 'widgets/table_style.dart';
import 'widgets/window_message.dart';

/// Opens the Enrollment list on one status, with nothing else narrowing it.
class EnrollmentLink extends ChangeNotifier {
  String? status;

  /// [status] as on the status chips; null is All.
  void open(String? status) {
    this.status = status;
    notifyListeners();
  }
}

class ApplicationsView extends StatefulWidget {
  /// What the header calls this page. The Enrollment page names itself; standing alone it is
  /// still the Applications screen.
  final String headerTitle;

  /// Reloads everything the page it lives on shows, not just this list -- the Enrollment page
  /// also holds unprocessed responses and the dashboard counts.
  final VoidCallback? onRefreshAll;

  /// Form responses nobody has turned into an application yet. They are the first stage of the
  /// same piece of work, so they belong in the same list rather than behind a tab.
  final List<EnrollmentResponseModel> pendingResponses;

  /// Opens the intake form for a response. Supplied by the page that owns ResponsesBloc, so
  /// this list stays usable (and testable) without it.
  final void Function(EnrollmentResponseModel response)? onProcessResponse;

  /// Creates the student's login for an approved application. Supplied by the page that owns
  /// LinkAccountsBloc, for the same reason.
  final void Function(String applicationId, String email)? onCreateLogin;

  /// The application whose login is being created right now, if any.
  final String? creatingLoginFor;

  /// Opens one student's full record -- grades, study load, evaluation, their own enrollment
  /// history -- from a row that has an account. Supplied by the page that can navigate; without
  /// it the names are plain text and the list still works.
  ///
  /// Only rows with an account can offer this. A form from someone who has no login yet is not
  /// a student record to open; it is still an application, and Create login is its next step.
  final void Function(String userId, String name)? onOpenStudent;

  /// Set by the dashboard's cards, which each open this list on one status.
  final EnrollmentLink? link;

  /// Why the new responses could not be loaded, if they could not.
  final String? responsesError;

  const ApplicationsView({
    super.key,
    this.headerTitle = 'Applications',
    this.onRefreshAll,
    this.pendingResponses = const [],
    this.onProcessResponse,
    this.onCreateLogin,
    this.creatingLoginFor,
    this.onOpenStudent,
    this.link,
    this.responsesError,
  });

  /// Asks again for the list [state] is showing, or failed to show.
  static LoadApplications reload(ApplicationsState state) => switch (state) {
        ApplicationsLoaded s => LoadApplications(statusFilter: s.statusFilter, filters: s.filters),
        ApplicationsError s => LoadApplications(statusFilter: s.statusFilter, filters: s.filters),
        _ => LoadApplications(),
      };

  @override
  State<ApplicationsView> createState() => _ApplicationsViewState();
}

class _ApplicationsViewState extends State<ApplicationsView> {
  final TextEditingController _searchController = TextEditingController();

  /// True while a printable sheet is being built, so the button can say so.
  bool _exporting = false;

  /// The application whose Official Enrollment Sheet is being built, if any.
  String? _printingSheetFor;

  @override
  void initState() {
    super.initState();
    final bloc = context.read<ApplicationsBloc>();
    if (bloc.state is ApplicationsInitial) {
      bloc.add(LoadApplications());
    }
    widget.link?.addListener(_openLink);
  }

  @override
  void didUpdateWidget(ApplicationsView old) {
    super.didUpdateWidget(old);
    if (old.link == widget.link) return;
    old.link?.removeListener(_openLink);
    widget.link?.addListener(_openLink);
  }

  void _openLink() {
    setState(_searchController.clear);
    context.read<ApplicationsBloc>().add(LoadApplications(statusFilter: widget.link!.status));
  }

  @override
  void dispose() {
    widget.link?.removeListener(_openLink);
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: BlocConsumer<ApplicationsBloc, ApplicationsState>(
        listener: (context, state) {
          if (state is ApplicationsActionSuccess) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(state.message),
                backgroundColor: AppColors.success,
                behavior: SnackBarBehavior.floating,
              ),
            );
          } else if (state is ApplicationsActionFailure) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(state.message),
                backgroundColor: AppColors.error,
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
        },
        builder: (context, state) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The status chips and Export live on the title row. They are how the office
              // moves around this page, not a second toolbar under it -- and the line of help
              // that used to sit here said what the title already says.
              PageHeader(
                title: widget.headerTitle,
                expandedAction: true,
                action: _buildSearchAndExport(context, state),
                onRefresh:
                    widget.onRefreshAll ??
                    () => context.read<ApplicationsBloc>().add(ApplicationsView.reload(state)),
              ),
              if (state is ApplicationsLoaded)
                EnrollmentFilterBar(
                  filters: state.filters,
                  programs: state.programs,
                  terms: state.terms,
                  onChanged: (f) => context.read<ApplicationsBloc>().add(
                    LoadApplications(statusFilter: state.statusFilter, filters: f),
                  ),
                  trailing: _buildStatusChips(context, state),
                ),
              if (widget.responsesError != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(32, 16, 32, 0),
                  child: Text(
                    'New responses could not be loaded. ${widget.responsesError}',
                    key: const ValueKey('responses_error'),
                    style: const TextStyle(fontSize: 13, color: AppColors.error),
                  ),
                ),
              // Content Area
              Expanded(child: _buildContent(context, state)),
            ],
          );
        },
      ),
    );
  }

  /// Search and Export, on the title row.
  ///
  /// Searching is the first thing the office does on this page when it is looking for one
  /// person, so the box is where the eye already is. Export sits beside it because what it
  /// sends is what the search leaves.
  Widget _buildSearchAndExport(BuildContext context, ApplicationsState state) => Row(
    mainAxisAlignment: MainAxisAlignment.end,
    children: [
      Flexible(child: _buildSearchField()),
      const SizedBox(width: 12),
      _buildExportMenu(state),
    ],
  );

  /// The status chips, on the Filters row: narrowing by status is a filter like the others.
  ///
  /// The strip scrolls on its own when the window is narrow, so the chips never push Export or
  /// the refresh button off the edge.
  Widget _buildStatusChips(BuildContext context, ApplicationsState state) {
    final currentFilter = (state is ApplicationsLoaded) ? state.statusFilter : null;

    const filters = [
      ('All', null),
      ('Pending', 'pending'),
      ('Approved', 'approved'),
      ('Active', 'active'),
      ('Confirmed', 'confirmed'),
      ('Withdrawn', 'withdrawn'),
      ('Rejected', 'rejected'),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final (label, value) in filters)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: ChoiceChip(
                label: Text(label),
                selected: currentFilter == value,
                onSelected: (selected) {
                  if (!selected) return;
                  context.read<ApplicationsBloc>().add(
                    LoadApplications(
                      statusFilter: value,
                      filters: (state is ApplicationsLoaded) ? state.filters : const EnrollmentListFilters(),
                    ),
                  );
                },
                selectedColor: AppColors.primary,
                labelStyle: TextStyle(
                  color: currentFilter == value ? Colors.white : const Color(0xFF475569),
                  fontWeight: currentFilter == value ? FontWeight.w700 : FontWeight.w500,
                  fontSize: 13,
                ),
                backgroundColor: const Color(0xFFF1F5F9),
                side: BorderSide(color: currentFilter == value ? AppColors.primary : const Color(0xFFE2E8F0)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                visualDensity: VisualDensity.compact,
              ),
            ),
        ],
      ),
    );
  }

  /// The list the office prints and hands over. It sends what the filters and the search box
  /// say, not a fixed page of it: the sheet has to match the screen it came from.
  Widget _buildExportMenu(ApplicationsState state) => MenuAnchor(
    builder: (context, menu, _) => OutlinedButton.icon(
      key: const ValueKey('open_enrollment_export_menu'),
      onPressed: _exporting ? null : () => menu.isOpen ? menu.close() : menu.open(),
      icon: _exporting
          ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(Icons.download_outlined, size: 18),
      label: const Text('Export'),
    ),
    menuChildren: [
      MenuItemButton(
        key: const ValueKey('export_enrollment_csv'),
        leadingIcon: const Icon(Icons.table_view_outlined, size: 18),
        onPressed: () => _exportCsv(state),
        child: const Text('Spreadsheet (CSV)'),
      ),
      MenuItemButton(
        key: const ValueKey('print_enrollment_list'),
        leadingIcon: const Icon(Icons.print_outlined, size: 18),
        onPressed: () => _printList(state),
        child: const Text('Printable list (PDF)'),
      ),
    ],
  );

  /// The search box, now at the end of the Filters row rather than in a band of its own.
  Widget _buildSearchField() => SizedBox(
    width: 300,
    height: 38,
    child: TextField(
      controller: _searchController,
      onChanged: (val) => setState(() {}),
      style: const TextStyle(fontSize: 13),
      decoration: InputDecoration(
        hintText: 'Search name, email or reference',
        hintStyle: TextStyle(color: Colors.grey.shade400, fontSize: 13),
        prefixIcon: const Icon(Icons.search, size: 18, color: Color(0xFF64748B)),
        prefixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
        suffixIcon: _searchController.text.isNotEmpty
            ? IconButton(
                icon: const Icon(Icons.clear, size: 16),
                splashRadius: 16,
                onPressed: () {
                  _searchController.clear();
                  setState(() {});
                },
              )
            : null,
        isDense: true,
        filled: true,
        fillColor: const Color(0xFFF8FAFC),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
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
  );

  /// The rows the search box leaves on screen.
  ///
  /// Shared with the exports on purpose: what is exported has to be what is being looked at.
  /// Exporting the unsearched list from a screen showing six rows is the kind of difference
  /// nobody notices until the wrong list has been handed over.
  List<EnrollmentApplicationModel> _applySearch(
    List<EnrollmentApplicationModel> apps,
    Map<int, String> programMap,
    Map<int, String> programNameMap,
  ) {
    final query = _searchController.text.trim().toLowerCase();
    if (query.isEmpty) return apps;
    return apps.where((app) {
      final name = (app.form?.fullName ?? '').toLowerCase();
      final progCode = (programMap[app.programId] ?? '').toLowerCase();
      final progName = (programNameMap[app.programId] ?? '').toLowerCase();
      final statusLabel = app.statusLabel.toLowerCase();
      final appId = app.applicationId.toLowerCase();
      // The reference the applicant was emailed, so quoting it finds them after processing too.
      final reference = applicationReference(app.responseId).toLowerCase();

      return name.contains(query) ||
          (app.responseId.isNotEmpty && reference == query) ||
          progCode.contains(query) ||
          progName.contains(query) ||
          statusLabel.contains(query) ||
          (app.schoolEmail ?? '').toLowerCase().contains(query) ||
          appId.contains(query);
    }).toList();
  }

  /// The new responses that belong on screen. They have no status, term or program yet, so they
  /// are part of All and of no narrower list.
  List<EnrollmentResponseModel> _visibleResponses(ApplicationsState state) {
    if (state is ApplicationsLoaded && (state.statusFilter != null || !state.filters.isEmpty)) return const [];
    final query = _searchController.text.trim().toLowerCase();
    if (query.isEmpty) return widget.pendingResponses;
    return widget.pendingResponses.where((r) {
      final form = r.data?.form;
      return r.emailAddress.toLowerCase().contains(query) ||
          r.reference.toLowerCase() == query ||
          (form?.fullName ?? '').toLowerCase().contains(query) ||
          (r.data?.intendedProgramCode ?? '').toLowerCase().contains(query) ||
          (form?.incomingCourse ?? '').toLowerCase().contains(query);
    }).toList();
  }

  /// Everything an export needs, gathered once from the state.
  ({
    List<EnrollmentApplicationModel> rows,
    Map<int, String> programs,
    Map<String, String> terms,
    String scopeNote,
  })?
  _exportData(ApplicationsState state) {
    if (state is! ApplicationsLoaded) return null;
    final codes = {for (final p in state.programs) p.programId: p.programCode};
    final names = {for (final p in state.programs) p.programId: p.programName};
    final terms = {for (final t in state.terms) t.termId: t.label};
    return (
      rows: _applySearch(state.applications, codes, names),
      programs: codes,
      terms: terms,
      scopeNote: enrollmentScopeNote(
        filters: state.filters,
        statusFilter: state.statusFilter,
        searchQuery: _searchController.text,
        programLabel: state.filters.programId == null ? null : codes[state.filters.programId],
      ),
    );
  }

  void _toast(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppColors.error : null,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _exportCsv(ApplicationsState state) {
    final data = _exportData(state);
    if (data == null || data.rows.isEmpty) {
      _toast('Nothing to export. The list is empty.');
      return;
    }
    downloadFile(
      buildCsv(enrollmentCsvHeaders, [
        for (final r in data.rows)
          enrollmentCsvRow(
            r,
            programLabel: data.programs[r.programId] ?? '',
            termLabel: data.terms[r.termId] ?? '',
          ),
      ]),
      'enrollment-list.csv',
      'text/csv',
    );
  }

  Future<void> _printList(ApplicationsState state) async {
    final data = _exportData(state);
    if (data == null || data.rows.isEmpty) {
      _toast('Nothing to print. The list is empty.');
      return;
    }
    setState(() => _exporting = true);
    try {
      await printEnrollmentList(
        rows: data.rows,
        programLabels: data.programs,
        termLabels: data.terms,
        scopeNote: data.scopeNote,
      );
    } catch (e) {
      _toast('Could not print. ${getFriendlyErrorMessage(e)}', isError: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Widget _buildContent(BuildContext context, ApplicationsState state) {
    if (state is ApplicationsLoading || state is ApplicationsInitial) {
      return const Center(child: CircularProgressIndicator(color: AppColors.primary));
    }

    // Not an empty list: the list could not be read.
    if (state is ApplicationsError && state.applications == null) {
      return LoadFailedNote(
        message: state.message,
        onRetry: widget.onRefreshAll ??
            () => context.read<ApplicationsBloc>().add(ApplicationsView.reload(state)),
      );
    }

    final apps = (state is ApplicationsLoaded)
        ? state.applications
        : (state is ApplicationsError ? state.applications ?? [] : <EnrollmentApplicationModel>[]);
    final programs = (state is ApplicationsLoaded)
        ? state.programs
        : (state is ApplicationsError ? state.programs ?? [] : <AcademicProgramModel>[]);
    final terms = (state is ApplicationsLoaded)
        ? state.terms
        : (state is ApplicationsError ? state.terms ?? [] : <AcademicTermModel>[]);

    final query = _searchController.text.trim().toLowerCase();
    final responses = _visibleResponses(state);

    if (apps.isEmpty && responses.isEmpty && query.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.folder_open_outlined, size: 64, color: Colors.grey.shade400),
            const SizedBox(height: 16),
            const Text(
              'No Applications Found',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Color(0xFF334155)),
            ),
            const SizedBox(height: 6),
            const Text(
              'No applications match the currently selected filter.',
              style: TextStyle(color: Color(0xFF64748B)),
            ),
          ],
        ),
      );
    }

    // Lookup maps
    final programMap = {for (var p in programs) p.programId: p.programCode};
    final programNameMap = {for (var p in programs) p.programId: p.programName};
    final termMap = {for (var t in terms) t.termId: t.label};

    final filteredApps = _applySearch(apps, programMap, programNameMap);

    if (filteredApps.isEmpty && responses.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.search_off_outlined, size: 64, color: Colors.grey.shade400),
            const SizedBox(height: 16),
            Text(
              'No applications found matching "$query"',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xFF334155)),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () {
                _searchController.clear();
                setState(() {});
              },
              icon: const Icon(Icons.clear, size: 16),
              label: const Text('Clear search'),
            ),
          ],
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Container(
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
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: FittedTable(
            minWidth: 900,
            builder: (context) => DataTable(
                      headingRowColor: TableStyle.headingRowColor,
                      horizontalMargin: TableStyle.horizontalMargin,
                      columnSpacing: TableStyle.columnSpacing,
                      // The name cell carries the school email underneath it now, so a row is
                      // two lines tall.
                      dataRowMinHeight: 52,
                      // Grows when a long name or email wraps on a narrow window.
                      dataRowMaxHeight: double.infinity,
                      columns: const [
                        DataColumn(
                          // Shares what the other columns leave, whatever is in it: one long
                          // email used to take the room of the columns to its right.
                          columnWidth: FlexColumnWidth(),
                          label: Flexible(child: Text('Applicant', style: TextStyle(fontWeight: FontWeight.w700))),
                        ),
                        DataColumn(
                          label: Flexible(child: Text('Program', style: TextStyle(fontWeight: FontWeight.w700))),
                        ),
                        DataColumn(
                          label: Flexible(child: Text('Term', style: TextStyle(fontWeight: FontWeight.w700))),
                        ),
                        DataColumn(
                          label: Flexible(child: Text('Status', style: TextStyle(fontWeight: FontWeight.w700))),
                        ),
                        DataColumn(
                          label: Flexible(child: Text('Yr', style: TextStyle(fontWeight: FontWeight.w700))),
                        ),
                        DataColumn(
                          label: Flexible(child: Text('Paid', style: TextStyle(fontWeight: FontWeight.w700))),
                        ),
                        DataColumn(
                          label: Flexible(child: Text('Confirmed', style: TextStyle(fontWeight: FontWeight.w700))),
                        ),
                        DataColumn(
                          label: Flexible(child: Text('Actions', style: TextStyle(fontWeight: FontWeight.w700))),
                        ),
                      ],
                      rows: [
                        ...responses.map(_responseRow),
                        ...filteredApps.map((app) {
                          final name = app.form?.fullName ?? 'Unnamed Applicant';
                          final prog = programMap[app.programId] ?? 'Prog #${app.programId}';
                          final term = termMap[app.termId] ?? 'Term';

                          return DataRow(
                            cells: [
                              DataCell(
                                // The school email reads under the name rather than in a column
                                // of its own. A full address is the widest thing in the table by
                                // some way, and it is a detail OF the person, not a fact to
                                // scan down a list -- so it costs a column that pushed the
                                // actions off the right-hand edge.
                                Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Flexible(child: _StudentNameCell(
                                          name: name,
                                          // The surname, not the whole name: the student search
                                          // matches first OR last name on its own.
                                          searchName: app.form?.lastName ?? name,
                                          userId: app.studentUserId,
                                          onOpenStudent: widget.onOpenStudent,
                                        )),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    _buildSchoolEmailCell(context, app, state),
                                  ],
                                ),
                              ),
                              DataCell(Text(prog, style: const TextStyle(fontWeight: FontWeight.w600))),
                              // Two lines, the year whole: "2026-2027" over "(1st Sem)".
                              DataCell(SizedBox(width: 84, child: Text(term))),
                              DataCell(_renderStatusBadge(app.status)),
                              DataCell(
                                Text(
                                  (app.form?.yearLevel != null && app.form!.yearLevel > 0)
                                      ? '${app.form!.yearLevel}'
                                      : '—',
                                ),
                              ),
                              DataCell(_buildPaidCell(app)),
                              DataCell(
                                Text(
                                  app.confirmedAt == null ? '—' : formatDate(app.confirmedAt!),
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ),
                              DataCell(_rowActions(context, app, programs, terms)),
                            ],
                          );
                        }),
                      ],
                    ),
          ),
        ),
      ),
    );
  }

  /// Prints the Official Enrollment Sheet for a confirmed enrollment: the same three-copy sheet
  /// the student's Study load window prints, built from the subjects they are Enrolled in for
  /// that term. A term with nothing finalized yet has nothing official to print, and says so.
  Future<void> _printEnrollmentSheet(
    EnrollmentApplicationModel app,
    List<AcademicProgramModel> programs,
    List<AcademicTermModel> terms,
  ) async {
    final studentId = app.studentUserId;
    if (studentId == null) return;
    setState(() => _printingSheetFor = app.applicationId);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final loads = await getIt<ClassRepository>().getStudentStudyLoads(studentId, app.termId);
      if (!loads.any((l) => l.isEnrolled)) {
        messenger.showSnackBar(const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('No enrolled subjects for this term yet. Finalize the study load first.'),
        ));
        return;
      }
      final name = app.form?.fullName ?? 'Student';
      final program = programs.where((p) => p.programId == app.programId).firstOrNull;
      final term = terms.where((t) => t.termId == app.termId).firstOrNull;
      final data = StudyLoadPrintData(
        studentName: name,
        lrn: app.form?.lrn,
        programCode: program?.programCode,
        yearLevel: app.form?.yearLevel,
        termLabel: term?.label ?? '',
        loads: loads,
      );
      final bytes = await buildStudyLoadPdf(data, logo: await loadSchoolLogo());
      final safeName = name.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
      await printPdf(bytes, 'Enrollment_Sheet_$safeName.pdf');
      await getIt<DocumentRepository>().recordPrinted(studentId, documentKind: DocumentKinds.enrollmentSheet);
    } catch (e) {
      messenger.showSnackBar(SnackBar(
        backgroundColor: AppColors.error,
        behavior: SnackBarBehavior.floating,
        content: Text('Could not print. ${getFriendlyErrorMessage(e)}'),
      ));
    } finally {
      if (mounted) setState(() => _printingSheetFor = null);
    }
  }

  /// The old system's "Re-send Enrollment Confirmation Email": says where it went, or why not.
  Future<void> _resendConfirmation(EnrollmentApplicationModel app) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final sentTo = await getIt<EnrollmentRepository>().resendConfirmation(app.applicationId);
      messenger.showSnackBar(SnackBar(
        backgroundColor: AppColors.success,
        behavior: SnackBarBehavior.floating,
        content: Text('Confirmation email sent to ${sentTo.join(' and ')}.'),
      ));
    } catch (e) {
      messenger.showSnackBar(SnackBar(
        backgroundColor: AppColors.error,
        behavior: SnackBarBehavior.floating,
        content: Text(getFriendlyErrorMessage(e)),
      ));
    }
  }

  /// What the row is ready for, and everything else behind the overflow.
  ///
  /// A row has one next step. Pending wants approving, approved wants a login, active wants
  /// confirming -- and Review is what you reach for when none of those is what you meant. Three
  /// buttons on every row made that choice look open when it is not, and made the table wider
  /// than the window so that the actions column was the first thing to go out of sight.
  ///
  /// Nothing is taken away: Reject and Withdraw are a click further off, which suits two actions
  /// that cannot be undone.
  Widget _rowActions(
    BuildContext context,
    EnrollmentApplicationModel app,
    List<AcademicProgramModel> programs,
    List<AcademicTermModel> terms,
  ) {
    final review = RowAction(
      label: 'Review',
      icon: Icons.open_in_new_rounded,
      itemKey: ValueKey('review_${app.applicationId}'),
      onPressed: () => _openReviewModal(context, app, programs, terms),
    );
    final withdraw = RowAction(
      label: 'Withdraw',
      icon: Icons.undo_rounded,
      destructive: true,
      itemKey: ValueKey('withdraw_${app.applicationId}'),
      onPressed: (app.canWithdraw && app.status != 1) ? () => _openWithdrawDialog(context, app) : null,
    );

    final moreKey = ValueKey('more_${app.applicationId}');

    if (app.status == 1) {
      return RowActions(
        moreKey: moreKey,
        // Approving opens the login, so without the enrollment fee the dialog asks for a reason.
        primary: Tooltip(
          message: app.needsFeeReason ? _feeNotRecorded : '',
          child: ElevatedButton(
            key: ValueKey('approve_${app.applicationId}'),
            onPressed: () => _openApproveDialog(context, app),
            child: const Text('Approve'),
          ),
        ),
        more: [
          review,
          RowAction(
            label: 'Reject',
            icon: Icons.cancel_outlined,
            destructive: true,
            itemKey: ValueKey('reject_${app.applicationId}'),
            onPressed: () => _openRejectDialog(context, app),
          ),
        ],
      );
    }

    if (app.status == 2 && widget.onCreateLogin != null) {
      final creating = widget.creatingLoginFor == app.applicationId;
      return RowActions(
        moreKey: moreKey,
        primary: ElevatedButton(
          key: ValueKey('create_login_${app.applicationId}'),
          onPressed: creating ? null : () => _openCreateLoginDialog(context, app),
          child: Text(creating ? 'Creating…' : 'Create login'),
        ),
        more: [review, withdraw],
      );
    }

    if (app.canConfirm) {
      return RowActions(
        moreKey: moreKey,
        // As for Approve: no fee and no reason yet means the dialog asks for one.
        primary: Tooltip(
          message: app.needsFeeReason ? _feeNotRecorded : '',
          child: ElevatedButton(
            key: ValueKey('confirm_${app.applicationId}'),
            onPressed: () => _openConfirmDialog(context, app),
            child: const Text('Confirm'),
          ),
        ),
        more: [review, withdraw],
      );
    }

    // A confirmed enrollment is what the Official Enrollment Sheet is printed from.
    if (app.status == 5) {
      final printing = _printingSheetFor == app.applicationId;
      return RowActions(
        moreKey: moreKey,
        primary: OutlinedButton.icon(
          key: ValueKey('print_sheet_${app.applicationId}'),
          onPressed: (printing || app.studentUserId == null)
              ? null
              : () => _printEnrollmentSheet(app, programs, terms),
          icon: printing
              ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.print_outlined, size: 16),
          label: const Text('Enrollment Sheet'),
        ),
        more: [
          review,
          RowAction(
            label: 'Re-send confirmation email',
            icon: Icons.forward_to_inbox_outlined,
            itemKey: ValueKey('resend_email_${app.applicationId}'),
            onPressed: () => _resendConfirmation(app),
          ),
          withdraw,
        ],
      );
    }

    // Nothing is pending on this row, so reading it is the action.
    return RowActions(
      moreKey: moreKey,
      primary: OutlinedButton(
        key: ValueKey('review_button_${app.applicationId}'),
        onPressed: () => _openReviewModal(context, app, programs, terms),
        child: const Text('Review'),
      ),
      more: [withdraw],
    );
  }

  /// A form response that nobody has processed yet. It has no program, term or year level --
  /// those are chosen while processing it -- so those cells are dashes rather than guesses.
  DataRow _responseRow(EnrollmentResponseModel r) {
    const dash = Text('—', style: TextStyle(color: AppColors.textMuted));
    return DataRow(
      key: ValueKey('response_row_${r.responseId}'),
      cells: [
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.mark_email_unread_outlined, size: 16, color: Color(0xFF64748B)),
              const SizedBox(width: 8),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.emailAddress, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Wrap(
                      spacing: 8,
                      children: [
                        Text(r.reference,
                            key: ValueKey('response_reference_${r.responseId}'),
                            style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary, letterSpacing: 1)),
                        Text(formatDate(r.timestamp),
                            style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const DataCell(dash),
        const DataCell(dash),
        DataCell(StatusBadge.tag(label: 'New response', icon: Icons.access_time_rounded)),
        const DataCell(dash),
        // One cell fewer since the school email moved under the name: a response has no
        // account, so there was never an address to show here anyway.
        const DataCell(dash),
        const DataCell(dash),
        DataCell(
          ElevatedButton(
            key: ValueKey('process_${r.responseId}'),
            onPressed: widget.onProcessResponse == null ? null : () => widget.onProcessResponse!(r),
            child: const Text('Process'),
          ),
        ),
      ],
    );
  }

  /// Creating the student's login, which used to be a tab of its own. The email is suggested
  /// from the one the Registrar already issued, and is editable because a typo in it is the
  /// thing that has to be fixable here.
  void _openCreateLoginDialog(BuildContext context, EnrollmentApplicationModel app) {
    final emailCtrl = TextEditingController(text: app.schoolEmail ?? '');
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        key: const ValueKey('create_login_dialog'),
        title: const Text('Create login'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Create the portal login for ${app.form?.fullName ?? "this student"}.'),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('create_login_email_field'),
              controller: emailCtrl,
              decoration: const InputDecoration(
                labelText: 'School email',
                hintText: 'student@dbtc-cebu.edu.ph',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogCtx).pop(), child: const Text('Cancel')),
          ElevatedButton(
            key: const ValueKey('create_login_submit'),
            onPressed: () {
              final email = emailCtrl.text.trim();
              if (email.isEmpty) {
                showWindowMessage(dialogCtx, 'Enter the school email to create the login.', error: true);
                return;
              }
              widget.onCreateLogin?.call(app.applicationId, email);
              Navigator.of(dialogCtx).pop();
            },
            child: const Text('Create login'),
          ),
        ],
      ),
    );
  }

  /// Paid is Accounting's tick on this term's enrollment fee: a record that it was paid, not the
  /// absence of a hold, so nobody shows as paid just because nothing was recorded against them.
  /// No amounts are stored in this system.
  Widget _buildPaidCell(EnrollmentApplicationModel app) {
    return app.enrollmentFeePaid
        ? StatusBadge.tag(label: 'Paid', icon: Icons.check_circle_outline_rounded)
        : StatusBadge.tag(label: 'Not paid', icon: Icons.cancel_outlined);
  }

  Widget _renderStatusBadge(int status) => StatusBadge.forEnrollmentStatus(status);

  Widget _buildSchoolEmailCell(
    BuildContext context,
    EnrollmentApplicationModel app,
    ApplicationsState state,
  ) {
    final hasSchoolEmail = app.schoolEmail != null && app.schoolEmail!.trim().isNotEmpty;

    if (hasSchoolEmail) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: Text(app.schoolEmail!, style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary))),
          if (app.status == 1 || app.status == 2) ...[
            const SizedBox(width: 4),
            IconButton(
              icon: const Icon(Icons.edit_outlined, size: 14, color: Color(0xFF64748B)),
              tooltip: 'Edit School Email',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              onPressed: () => _openEditSchoolEmailDialog(context, app, state),
            ),
          ],
        ],
      );
    }

    if (app.status == 2) {
      return ActionChip(
        avatar: const Icon(Icons.add, size: 13, color: Color(0xFFD97706)),
        label: const Text(
          'Not set',
          style: TextStyle(color: Color(0xFFB45309), fontWeight: FontWeight.w700, fontSize: 11),
        ),
        backgroundColor: const Color(0xFFFEF3C7),
        side: const BorderSide(color: Color(0xFFFDE68A)),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0),
        visualDensity: VisualDensity.compact,
        onPressed: () => _openEditSchoolEmailDialog(context, app, state),
      );
    }

    if (app.status == 1) {
      return TextButton.icon(
        onPressed: () => _openEditSchoolEmailDialog(context, app, state),
        icon: const Icon(Icons.add, size: 13),
        label: const Text('Add email', style: TextStyle(fontSize: 11)),
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      );
    }

    return const Text('—', style: TextStyle(color: Color(0xFF94A3B8)));
  }

  void _openEditSchoolEmailDialog(
    BuildContext context,
    EnrollmentApplicationModel app,
    ApplicationsState state,
  ) {
    EditSchoolEmailDialog.show(
      context,
      applicationId: app.applicationId,
      applicantName: app.form?.fullName ?? 'Applicant',
      currentSchoolEmail: app.schoolEmail,
      onSaved: (_) {
        context.read<ApplicationsBloc>().add(
          LoadApplications(
            statusFilter: (state is ApplicationsLoaded) ? state.statusFilter : null,
            filters: (state is ApplicationsLoaded) ? state.filters : const EnrollmentListFilters(),
          ),
        );
      },
    );
  }

  void _openReviewModal(
    BuildContext context,
    EnrollmentApplicationModel app,
    List<AcademicProgramModel> programs,
    List<AcademicTermModel> terms,
  ) {
    // Request full detail
    context.read<ApplicationsBloc>().add(ViewApplicationDetail(app.applicationId));

    showDialog(
      context: context,
      builder: (dialogCtx) => BlocProvider.value(
        value: context.read<ApplicationsBloc>(),
        child: _ApplicationDetailDialog(
          fallbackApp: app,
          programs: programs,
          terms: terms,
          onOpenStudent: widget.onOpenStudent,
        ),
      ),
    ).then((_) {
      if (context.mounted) {
        context.read<ApplicationsBloc>().add(ClearApplicationDetail());
      }
    });
  }

  static const _feeNotRecorded = 'Accounting has not recorded the enrollment fee';

  /// Asked by Approve and by Confirm when there is no enrollment fee; the server refuses without it.
  List<Widget> _unpaidFeeReasonField(TextEditingController controller) => [
        const SizedBox(height: 16),
        const Text(
          '$_feeNotRecorded.',
          style: TextStyle(fontWeight: FontWeight.w600, color: Color(0xFF991B1B)),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('unpaid_fee_reason_field'),
          controller: controller,
          maxLines: 2,
          maxLength: 500,
          decoration: const InputDecoration(
            labelText: 'Reason for enrolling without it (required)',
            border: OutlineInputBorder(),
          ),
        ),
      ];

  void _openApproveDialog(BuildContext context, EnrollmentApplicationModel app) {
    final reasonCtrl = TextEditingController();
    const validYearLevels = [1, 2, 3, 4, 5];
    final currentYear = app.form?.yearLevel;
    int selectedYearLevel = (currentYear != null && validYearLevels.contains(currentYear))
        ? currentYear
        : validYearLevels.first;

    showDialog(
      context: context,
      builder: (dialogCtx) => BlocProvider.value(
        value: context.read<ApplicationsBloc>(),
        child: StatefulBuilder(
          builder: (ctx, setState) {
            return AlertDialog(
              title: const Text('Approve Application'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Are you sure you want to approve the application for ${app.form?.fullName ?? "this applicant"}?',
                  ),
                  if (app.isReturning) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Returning student. ${app.changedFields.isEmpty ? 'No changes since the last enrollment.' : 'Changed: ${app.changedFields.join(', ')}.'}\n'
                      'No login is needed: approving enrolls them for this term, ready for their study load.',
                      key: const ValueKey('approve_returning_note'),
                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ],
                  const SizedBox(height: 16),
                  const Text(
                    'Confirmed Year Level (Registrar Override):',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<int>(
                    isExpanded: true,
                    initialValue: selectedYearLevel,
                    decoration: const InputDecoration(border: OutlineInputBorder()),
                    items: validYearLevels.map((y) {
                      return DropdownMenuItem(
                        value: y,
                        child: Text('Year $y', overflow: TextOverflow.ellipsis, maxLines: 1),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setState(() => selectedYearLevel = val);
                      }
                    },
                  ),
                  if (app.needsFeeReason) ..._unpaidFeeReasonField(reasonCtrl),
                ],
              ),
              actions: [
                TextButton(onPressed: () => Navigator.of(dialogCtx).pop(), child: const Text('Cancel')),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: reasonCtrl,
                  builder: (_, value, _) {
                    final reason = value.text.trim();
                    return ElevatedButton(
                      key: const ValueKey('approve_submit'),
                      onPressed: app.needsFeeReason && reason.isEmpty
                          ? null
                          : () {
                              context.read<ApplicationsBloc>().add(ApproveApplicationEvent(
                                    app.applicationId,
                                    yearLevel: selectedYearLevel,
                                    unpaidFeeReason: app.needsFeeReason ? reason : null,
                                  ));
                              Navigator.of(dialogCtx).pop();
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF10B981),
                        foregroundColor: Colors.white,
                      ),
                      child: const Text('Confirm Approval'),
                    );
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Confirming this term's enrollment. An unpaid balance is said out loud here rather than
  /// blocking the button: Accounting's record can lag a payment made at the counter minutes ago,
  /// and the Registrar is the one who can see both. She decides; the system records it.
  ///
  /// An enrollment fee Accounting has not recorded needs a written reason before it can go ahead.
  void _openConfirmDialog(BuildContext context, EnrollmentApplicationModel app) {
    final name = app.form?.fullName ?? 'this student';
    final reasonCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (dialogCtx) => BlocProvider.value(
        value: context.read<ApplicationsBloc>(),
        child: AlertDialog(
          key: const ValueKey('confirm_enrollment_dialog'),
          title: const Text('Confirm enrollment'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Confirm $name\'s enrollment for this term? '
                'The student is emailed a confirmation, and the Enrollment Sheet can be printed.',
              ),
              if (app.hasUnpaidBalance) ...[
                const SizedBox(height: 12),
                Container(
                  key: const ValueKey('confirm_unpaid_warning'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFFECACA)),
                  ),
                  child: const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline, size: 18, color: Color(0xFF991B1B)),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Accounting is still holding this student for an unpaid balance. You '
                          'can still confirm \u2014 if they have just paid, the hold may not be '
                          'lifted yet.',
                          style: TextStyle(fontSize: 13, color: Color(0xFF991B1B)),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (app.needsFeeReason) ..._unpaidFeeReasonField(reasonCtrl),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialogCtx).pop(), child: const Text('Cancel')),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: reasonCtrl,
              builder: (_, value, _) {
                final reason = value.text.trim();
                return ElevatedButton(
                  key: const ValueKey('confirm_enrollment_submit'),
                  onPressed: app.needsFeeReason && reason.isEmpty
                      ? null
                      : () {
                          context.read<ApplicationsBloc>().add(ConfirmEnrollmentEvent(
                                app.applicationId,
                                unpaidFeeReason: app.needsFeeReason ? reason : null,
                              ));
                          Navigator.of(dialogCtx).pop();
                        },
                  child: const Text('Confirm enrollment'),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  /// Withdrawing this term's enrollment. One term undone, not a student leaving the school --
  /// the dialog says so, because the two are a few clicks apart and look alike.
  void _openWithdrawDialog(BuildContext context, EnrollmentApplicationModel app) {
    final reasonCtrl = TextEditingController();
    final name = app.form?.fullName ?? 'this student';

    showDialog(
      context: context,
      builder: (dialogCtx) => BlocProvider.value(
        value: context.read<ApplicationsBloc>(),
        child: AlertDialog(
          key: const ValueKey('withdraw_enrollment_dialog'),
          title: const Text('Withdraw enrollment'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Withdraw $name\'s enrollment for this term?'),
              const SizedBox(height: 8),
              const Text(
                'They keep their account and their records. This is one term undone, not a '
                'student leaving the school.',
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('withdraw_reason_field'),
                controller: reasonCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Reason (optional)',
                  hintText: 'e.g. Transferred, did not push through...',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialogCtx).pop(), child: const Text('Cancel')),
            ElevatedButton(
              key: const ValueKey('withdraw_enrollment_submit'),
              onPressed: () {
                context.read<ApplicationsBloc>().add(
                  WithdrawEnrollmentEvent(
                    app.applicationId,
                    reason: reasonCtrl.text.trim().isNotEmpty ? reasonCtrl.text.trim() : null,
                  ),
                );
                Navigator.of(dialogCtx).pop();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEF4444),
                foregroundColor: Colors.white,
              ),
              child: const Text('Withdraw'),
            ),
          ],
        ),
      ),
    );
  }

  void _openRejectDialog(BuildContext context, EnrollmentApplicationModel app) {
    final reasonCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (dialogCtx) => BlocProvider.value(
        value: context.read<ApplicationsBloc>(),
        child: AlertDialog(
          title: const Text('Reject Application'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Specify reason for rejecting ${app.form?.fullName ?? "this applicant"}:'),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('reject_reason_field'),
                controller: reasonCtrl,
                maxLines: 3,
                maxLength: 1000,
                decoration: const InputDecoration(
                  hintText: 'e.g. Incomplete requirements, invalid credentials...',
                  helperText: 'Required. It is kept on the application.',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialogCtx).pop(), child: const Text('Cancel')),
            // A rejection needs a reason (UAT-005): the button waits for one.
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: reasonCtrl,
              builder: (_, value, _) => ElevatedButton(
                key: const ValueKey('confirm_reject_button'),
                onPressed: value.text.trim().isEmpty
                    ? null
                    : () {
                        context.read<ApplicationsBloc>().add(
                          RejectApplicationEvent(app.applicationId, reason: value.text.trim()),
                        );
                        Navigator.of(dialogCtx).pop();
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFEF4444),
                  foregroundColor: Colors.white,
                ),
                child: const Text('Confirm Rejection'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The student's name in the list. A row that reached an account opens that student's record;
/// one that has not is plain text, because there is no record to open yet.
class _StudentNameCell extends StatelessWidget {
  final String name;

  /// What the Students page is asked to search for. One name, normally the surname.
  final String searchName;
  final String? userId;
  final void Function(String userId, String name)? onOpenStudent;

  const _StudentNameCell({required this.name, required this.searchName, this.userId, this.onOpenStudent});

  @override
  Widget build(BuildContext context) {
    final canOpen = userId != null && userId!.isNotEmpty && onOpenStudent != null;
    if (!canOpen) {
      return Text(
        name,
        style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
      );
    }

    return Tooltip(
      message: 'Open student record',
      child: InkWell(
        key: ValueKey('open_student_$userId'),
        onTap: () => onOpenStudent!(userId!, searchName),
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
          child: Text(
            name,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              color: AppColors.primary,
              decoration: TextDecoration.underline,
              decorationColor: AppColors.primary,
            ),
          ),
        ),
      ),
    );
  }
}

class _ApplicationDetailDialog extends StatelessWidget {
  final EnrollmentApplicationModel fallbackApp;
  final List<AcademicProgramModel> programs;
  final List<AcademicTermModel> terms;
  final void Function(String userId, String name)? onOpenStudent;

  const _ApplicationDetailDialog({
    required this.fallbackApp,
    required this.programs,
    required this.terms,
    this.onOpenStudent,
  });

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ApplicationsBloc, ApplicationsState>(
      builder: (context, state) {
        final detail =
            (state is ApplicationsLoaded &&
                state.selectedDetail != null &&
                state.selectedDetail!.applicationId == fallbackApp.applicationId)
            ? state.selectedDetail!
            : fallbackApp;

        final form = detail.form;
        final changed = {for (final f in detail.changedFields) f.toLowerCase()};
        Widget pair(String label, String value) =>
            _buildInfoPair(label, value, changed: changed.contains(label.toLowerCase()));
        final progName = programs
            .firstWhere(
              (p) => p.programId == detail.programId,
              orElse: () => AcademicProgramModel(programId: 0, programCode: '—', programName: '—'),
            )
            .programName;
        final termLabel = terms
            .firstWhere(
              (t) => t.termId == detail.termId,
              orElse: () => AcademicTermModel(termId: '', schoolYear: '—', semester: 0),
            )
            .label;

        return Dialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 30),
          child: Container(
            width: 800,
            height: 680,
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
            child: Column(
              children: [
                // Header
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
                  decoration: const BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              form?.fullName ?? 'Application Review',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Application ID: ${detail.applicationId}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12, color: Color(0xFFBFDBFE)),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Row(
                        children: [
                          // The office reads an application and then wants the person behind it:
                          // what they carried last term, what they passed. Closing this and
                          // searching the Students page for a name already on screen is the step
                          // this removes.
                          if (onOpenStudent != null && detail.studentUserId != null)
                            TextButton.icon(
                              key: const ValueKey('open_student_record'),
                              onPressed: () {
                                Navigator.of(context).pop();
                                onOpenStudent!(
                                  detail.studentUserId!,
                                  form?.lastName ?? fallbackApp.form?.lastName ?? '',
                                );
                              },
                              icon: const Icon(Icons.person_search_rounded, size: 18),
                              label: const Text('Open student record'),
                              style: TextButton.styleFrom(foregroundColor: Colors.white),
                            ),
                          IconButton(
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.close, color: Colors.white70),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                // Body
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Status Card
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Row(
                            children: [
                              Expanded(child: pair('Program', progName)),
                              Expanded(child: pair('Term', termLabel)),
                              Expanded(
                                child: pair(
                                  'Year Level',
                                  (form != null && form.yearLevel > 0) ? 'Year ${form.yearLevel}' : '—',
                                ),
                              ),
                              Expanded(child: pair('Submission Date', formatDate(detail.createdAt))),
                            ],
                          ),
                        ),
                        // UAT-005: why it was rejected is read here, not dug out of the Activity Log.
                        if (detail.status == 3) ...[
                          const SizedBox(height: 12),
                          Container(
                            key: const ValueKey('rejected_banner'),
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF2F2),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: const Color(0xFFFCA5A5)),
                            ),
                            child: Text(
                              [
                                detail.rejectedAt != null
                                    ? 'Rejected on ${formatDate(detail.rejectedAt!)}.'
                                    : 'Rejected.',
                                (detail.rejectionReason?.trim().isNotEmpty ?? false)
                                    ? 'Reason: ${detail.rejectionReason!.trim()}'
                                    : 'No reason was recorded.',
                              ].join(' '),
                              style: const TextStyle(
                                fontSize: 13,
                                color: Color(0xFF991B1B),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                        if (!detail.enrollmentFeePaid && detail.unpaidFeeReason != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            'Approved without the enrollment fee. Reason: ${detail.unpaidFeeReason}',
                            key: const ValueKey('unpaid_fee_reason'),
                            style: const TextStyle(
                                fontSize: 13, color: Color(0xFF991B1B), fontWeight: FontWeight.w600),
                          ),
                        ],
                        if (detail.isReturning) ...[
                          const SizedBox(height: 12),
                          Container(
                            key: const ValueKey('returning_banner'),
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF3C7),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: const Color(0xFFFCD34D)),
                            ),
                            child: Text(
                              detail.changedFields.isEmpty
                                  ? 'Returning student, enrolled online. No changes since the last enrollment.'
                                  : 'Returning student, enrolled online. Changed since the last enrollment: '
                                        '${detail.changedFields.join(', ')}. Changed fields are highlighted below.',
                              style: const TextStyle(
                                fontSize: 13,
                                color: Color(0xFF92400E),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 24),

                        // Section 1
                        _buildSectionTitle('Biographical Details'),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(child: pair('First Name', form?.firstName ?? '—')),
                            Expanded(
                              child: pair(
                                'Middle Name',
                                form?.middleName.isNotEmpty == true ? form!.middleName : '—',
                              ),
                            ),
                            Expanded(child: pair('Last Name', form?.lastName ?? '—')),
                            Expanded(
                              child: pair('Suffix', form?.suffix.isNotEmpty == true ? form!.suffix : '—'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(child: pair('Date of Birth', formatDateText(form?.dateOfBirth))),
                            Expanded(child: pair('Place of Birth', form?.placeOfBirth ?? '—')),
                            Expanded(child: pair('Sex', form?.sex ?? '—')),
                            Expanded(child: pair('Civil Status', form?.civilStatus ?? '—')),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(child: pair('Nationality', form?.nationality ?? '—')),
                            Expanded(child: pair('Mobile Number', form?.mobileNumber ?? '—')),
                            Expanded(
                              child: pair('Previous Physical Student ID', form?.previousStudentID ?? 'None'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'LRN (Learner Reference Number)',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Row(
                                    children: [
                                      Text(
                                        form?.lrn?.isNotEmpty == true ? form!.lrn! : 'No LRN recorded',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: form?.lrn?.isNotEmpty == true
                                              ? const Color(0xFF0F172A)
                                              : const Color(0xFF94A3B8),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      if (detail.status == 1 || detail.status == 2)
                                        TextButton.icon(
                                          onPressed: () {
                                            EditLrnDialog.showForApplication(
                                              context,
                                              applicationId: detail.applicationId,
                                              applicantName: form?.fullName ?? 'Applicant',
                                              currentLrn: form?.lrn,
                                              onSaved: (_) {
                                                context.read<ApplicationsBloc>().add(
                                                  ViewApplicationDetail(detail.applicationId),
                                                );
                                              },
                                            );
                                          },
                                          icon: const Icon(Icons.edit_outlined, size: 14),
                                          label: const Text('Edit LRN', style: TextStyle(fontSize: 12)),
                                          style: TextButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                            minimumSize: Size.zero,
                                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                          ),
                                        )
                                      else
                                        Tooltip(
                                          message: detail.status == 4
                                              ? 'Application already linked to student. Edit LRN in student profile instead.'
                                              : 'Cannot edit LRN for rejected application.',
                                          child: Icon(
                                            Icons.info_outline,
                                            size: 16,
                                            color: Colors.grey.shade400,
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'School Email (@dbtc-cebu.edu.ph)',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  if (detail.isReturning)
                                    const Text(
                                      'Already has a student account',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF0F172A),
                                      ),
                                    )
                                  else
                                    Row(
                                      children: [
                                        if (detail.schoolEmail != null && detail.schoolEmail!.isNotEmpty)
                                          Flexible(
                                            child: Text(
                                              detail.schoolEmail!,
                                              style: const TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                                color: Color(0xFF0F172A),
                                              ),
                                            ),
                                          )
                                        else if (detail.status == 2)
                                          ActionChip(
                                            avatar: const Icon(Icons.add, size: 13, color: Color(0xFFD97706)),
                                            label: const Text(
                                              'Not set',
                                              style: TextStyle(
                                                color: Color(0xFFB45309),
                                                fontWeight: FontWeight.w700,
                                                fontSize: 11,
                                              ),
                                            ),
                                            backgroundColor: const Color(0xFFFEF3C7),
                                            side: const BorderSide(color: Color(0xFFFDE68A)),
                                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0),
                                            visualDensity: VisualDensity.compact,
                                            onPressed: () {
                                              EditSchoolEmailDialog.show(
                                                context,
                                                applicationId: detail.applicationId,
                                                applicantName: form?.fullName ?? 'Applicant',
                                                currentSchoolEmail: detail.schoolEmail,
                                                onSaved: (_) {
                                                  context.read<ApplicationsBloc>().add(
                                                    ViewApplicationDetail(detail.applicationId),
                                                  );
                                                },
                                              );
                                            },
                                          )
                                        else
                                          const Text(
                                            'No school email set',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: Color(0xFF94A3B8),
                                            ),
                                          ),
                                        const SizedBox(width: 8),
                                        if (detail.status == 1 || detail.status == 2)
                                          TextButton.icon(
                                            onPressed: () {
                                              EditSchoolEmailDialog.show(
                                                context,
                                                applicationId: detail.applicationId,
                                                applicantName: form?.fullName ?? 'Applicant',
                                                currentSchoolEmail: detail.schoolEmail,
                                                onSaved: (_) {
                                                  context.read<ApplicationsBloc>().add(
                                                    ViewApplicationDetail(detail.applicationId),
                                                  );
                                                },
                                              );
                                            },
                                            icon: const Icon(Icons.edit_outlined, size: 14),
                                            label: const Text('Edit Email', style: TextStyle(fontSize: 12)),
                                            style: TextButton.styleFrom(
                                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                              minimumSize: Size.zero,
                                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                            ),
                                          )
                                        else
                                          Tooltip(
                                            message: detail.status == 4
                                                ? 'Application already linked to student.'
                                                : 'Cannot edit school email for rejected application.',
                                            child: Icon(
                                              Icons.info_outline,
                                              size: 16,
                                              color: Colors.grey.shade400,
                                            ),
                                          ),
                                      ],
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),

                        // Section 2
                        _buildSectionTitle('Address'),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(child: pair('Barangay', form?.barangay ?? '—')),
                            Expanded(child: pair('City / Municipality', form?.cityMunicipality ?? '—')),
                            Expanded(child: pair('Province', form?.province ?? '—')),
                            Expanded(child: pair('ZIP Code', form?.zipCode ?? '—')),
                          ],
                        ),
                        const SizedBox(height: 24),

                        // Section 3
                        _buildSectionTitle('Educational Background'),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(child: pair('Last School Attended', form?.lastSchoolAttended ?? '—')),
                            Expanded(child: pair('School Address', form?.schoolAddress ?? '—')),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(child: pair('SHS Strand', form?.strandName ?? '—')),
                            Expanded(child: pair('Year Graduated', formatYearText(form?.yearGraduated))),
                            Expanded(
                              child: pair(
                                'Previous College',
                                form?.previousCollege.isNotEmpty == true ? form!.previousCollege : 'None',
                              ),
                            ),
                            Expanded(
                              child: pair(
                                'Previous Course',
                                form?.previousCourse.isNotEmpty == true ? form!.previousCourse : 'None',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),

                        // Section 4: Contacts
                        _buildSectionTitle('Emergency Contacts (${detail.contacts.length})'),
                        const SizedBox(height: 12),
                        if (detail.contacts.isEmpty)
                          const Text('No emergency contacts recorded.', style: TextStyle(color: Colors.grey))
                        else
                          ...detail.contacts.map((c) {
                            return Container(
                              padding: const EdgeInsets.all(12),
                              margin: const EdgeInsets.only(bottom: 8),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: const Color(0xFFE2E8F0)),
                              ),
                              child: Row(
                                children: [
                                  Expanded(child: pair('Name', c.fullName)),
                                  Expanded(child: pair('Relation', c.relationName)),
                                  Expanded(child: pair('Occupation', c.occupation)),
                                  Expanded(child: pair('Phone', c.contactNo)),
                                ],
                              ),
                            );
                          }),
                      ],
                    ),
                  ),
                ),
                // Footer
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                  decoration: const BoxDecoration(
                    color: Color(0xFFF8FAFC),
                    border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
                    borderRadius: BorderRadius.vertical(bottom: Radius.circular(16)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      ElevatedButton(
                        onPressed: () => Navigator.of(context).pop(),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                        ),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFF1E293B)),
    );
  }

  Widget _buildInfoPair(String label, String value, {bool changed = false}) {
    final pair = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF64748B)),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF0F172A)),
        ),
        if (changed)
          const Text(
            'changed',
            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFFB45309)),
          ),
      ],
    );
    if (!changed) return pair;
    return Container(
      key: ValueKey('changed_$label'),
      margin: const EdgeInsets.only(right: 8),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(6)),
      child: pair,
    );
  }
}
