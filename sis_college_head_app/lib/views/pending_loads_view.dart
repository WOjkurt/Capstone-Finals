import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../blocs/pending_loads_bloc.dart';
import '../models/class_models.dart';
import '../models/grading_models.dart';
import '../theme/app_theme.dart';
import 'widgets/page_header.dart';
import 'widgets/status_badge.dart';
import 'widgets/student_load_dialog.dart';
import 'widgets/ui.dart';

/// What this College Head has sent to the Registrar and is still waiting on. Only the
/// Registrar can finalize or reject a pending load; opening a row shows the load itself.
class PendingLoadsView extends StatefulWidget {
  const PendingLoadsView({super.key});

  @override
  State<PendingLoadsView> createState() => _PendingLoadsViewState();
}

class _PendingLoadsViewState extends State<PendingLoadsView> {
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    context.read<PendingLoadsBloc>().add(PendingLoadsStarted());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _open(PendingLoadsState state, PendingStudyLoadSummaryModel p) {
    final term = state.selectedTerm;
    if (term == null) return;
    final parts = p.fullName.trim().split(RegExp(r'\s+'));
    StudentLoadDialog.show(
      context,
      student: UserSearchResultModel(
        userId: p.userId,
        firstname: parts.isEmpty ? '' : parts.first,
        lastname: parts.length > 1 ? parts.sublist(1).join(' ') : '',
        email: '',
        programCode: p.programCode,
        yearLevel: p.yearLevel,
        role: 5,
        lrn: p.lrn,
      ),
      termId: term.termId,
      termLabel: term.label,
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<PendingLoadsBloc, PendingLoadsState>(
      builder: (context, state) {
        final bloc = context.read<PendingLoadsBloc>();
        final visible = state.visible;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeader(
              title: 'Pending loads',
              onRefresh: () => bloc.add(PendingLoadsRefreshed()),
            ),
            FilterBar(children: [
              TermPicker(
                terms: state.terms,
                selectedTermId: state.selectedTermId,
                onChanged: (id) => bloc.add(PendingLoadsTermSelected(id)),
              ),
              SearchBox(
                key: const ValueKey('pending_search_field'),
                controller: _searchCtrl,
                hint: 'Name or LRN',
                onChanged: (v) => bloc.add(PendingLoadsFiltered(query: v)),
              ),
              FilterDropdown<String?>(
                key: const ValueKey('pending_program_filter'),
                label: 'Program',
                width: 160,
                value: state.programCode,
                options: [
                  (null, 'All programs'),
                  for (final c in state.programCodes) (c, c),
                ],
                onChanged: (v) => bloc.add(
                    PendingLoadsFiltered(programCode: v, clearProgram: v == null)),
              ),
              FilterDropdown<int?>(
                key: const ValueKey('pending_year_filter'),
                label: 'Year',
                width: 130,
                value: state.yearLevel,
                options: [
                  (null, 'All years'),
                  for (final y in state.yearLevels) (y, 'Year $y'),
                ],
                onChanged: (v) =>
                    bloc.add(PendingLoadsFiltered(yearLevel: v, clearYear: v == null)),
              ),
              FilterDropdown<bool>(
                key: const ValueKey('pending_units_filter'),
                label: 'Units',
                width: 170,
                value: state.overloadedOnly,
                options: const [
                  (false, 'Any load'),
                  (true, 'Over the limit'),
                ],
                onChanged: (v) => bloc.add(PendingLoadsFiltered(overloadedOnly: v)),
              ),
              if (!state.isLoading && state.pending.isNotEmpty) CountLabel(_summary(state)),
            ]),
            Expanded(child: _buildBody(state, visible)),
          ],
        );
      },
    );
  }

  String _summary(PendingLoadsState state) => [
        '${state.studentCount} student${state.studentCount == 1 ? '' : 's'}',
        '${state.subjectCount} subject${state.subjectCount == 1 ? '' : 's'}',
        if (state.overloadedCount > 0) '${state.overloadedCount} over the limit',
      ].join(' · ');

  Widget _buildBody(PendingLoadsState state, List<PendingStudyLoadSummaryModel> visible) {
    if (state.isLoading || state.isLoadingTerms) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.errorMessage != null) {
      return EmptyState(
        icon: Icons.error_outline_rounded,
        message: state.errorMessage!,
        color: AppColors.error,
      );
    }
    if (state.selectedTermId == null) {
      return const EmptyState(
        icon: Icons.calendar_month_rounded,
        message: 'Pick a term to see what is waiting with the Registrar.',
      );
    }
    if (state.pending.isEmpty) {
      return const EmptyState(
        key: ValueKey('pending_empty'),
        icon: Icons.inbox_rounded,
        message: 'Nothing is waiting for the Registrar this term.',
      );
    }
    if (visible.isEmpty) {
      return const EmptyState(
        icon: Icons.filter_alt_off_rounded,
        message: 'No pending loads match these filters.',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xl),
      itemCount: visible.length,
      separatorBuilder: (_, _) => const SizedBox(height: Space.sm),
      itemBuilder: (_, i) => _row(state, visible[i]),
    );
  }

  Widget _row(PendingLoadsState state, PendingStudyLoadSummaryModel p) {
    void open() => _open(state, p);
    return AppCard(
      key: ValueKey('pending_row_${p.userId}'),
      onTap: open,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.fullName, style: AppText.rowTitle),
                    const SizedBox(height: Space.xs),
                    Text(
                      detailsLine([
                        p.programCode,
                        if (p.yearLevel != null) 'Year ${p.yearLevel}',
                        if (p.lrn != null && p.lrn!.isNotEmpty) 'LRN ${p.lrn}',
                      ]),
                      style: AppText.meta,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Space.md),
              Text(
                '${p.pendingCount} subject${p.pendingCount == 1 ? '' : 's'} · ${p.pendingUnitsLabel} units',
                style: AppText.metaStrong,
              ),
              const SizedBox(width: Space.md),
              StatusBadge.pending(label: 'Waiting'),
              const SizedBox(width: Space.md),
              OutlinedButton(onPressed: open, child: const Text('Open')),
            ],
          ),
          if (p.isOverloaded) ...[
            const SizedBox(height: Space.md),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Text(
                [
                  'Over the limit: ${p.termUnitsLabel} units.',
                  if (p.overloadReason != null && p.overloadReason!.isNotEmpty)
                    p.overloadReason!,
                  if (p.overloadApprovedBy != null && p.overloadApprovedBy!.isNotEmpty)
                    '(${p.overloadApprovedBy})',
                ].join(' '),
                style: const TextStyle(fontSize: 13, color: Color(0xFF92400E)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
