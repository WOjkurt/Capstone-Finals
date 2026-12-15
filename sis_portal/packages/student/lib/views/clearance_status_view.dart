import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import '../blocs/clearance_bloc.dart';
import '../models/grading_models.dart';
import '../models/payment_models.dart';
import '../theme/app_theme.dart';
import 'widgets/page_header.dart';
import 'widgets/status_badge.dart';

class ClearanceStatusView extends StatefulWidget {
  final String userId;

  const ClearanceStatusView({super.key, required this.userId});

  @override
  State<ClearanceStatusView> createState() => _ClearanceStatusViewState();
}

class _ClearanceStatusViewState extends State<ClearanceStatusView> {
  @override
  void initState() {
    super.initState();
    _loadClearances();
  }

  void _loadClearances({bool refresh = false}) {
    context.read<ClearanceBloc>().add(
          LoadClearancesEvent(userId: widget.userId, refresh: refresh),
        );
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ClearanceBloc, ClearanceState>(
      builder: (context, state) {
        return Scaffold(
          backgroundColor: AppColors.scaffoldBg,
          body: RefreshIndicator(
            onRefresh: () async {
              _loadClearances(refresh: true);
            },
            color: AppColors.primary,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: _buildHeader(state),
                ),
                ..._buildBodySlivers(state),
              ],
            ),
          ),
        );
      },
    );
  }

  // ── Header Section ─────────────────────────────────────────────────────────

  Widget _buildHeader(ClearanceState state) {
    return PageHeader(
      title: 'Clearance Status',
      onRefresh: () => _loadClearances(refresh: true),
    );
  }

  // ── Body Slivers ───────────────────────────────────────────────────────────

  List<Widget> _buildBodySlivers(ClearanceState state) {
    if (state is ClearanceLoading || state is ClearanceInitial) {
      return [
        const SliverFillRemaining(
          child: Center(
            child: CircularProgressIndicator(),
          ),
        ),
      ];
    }

    if (state is ClearanceError) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(20.0),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.error_outline_rounded,
                          size: 40, color: AppColors.error),
                      const SizedBox(height: 10),
                      const Text(
                        'Failed to Load Clearances',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        state.message,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 14),
                      ElevatedButton.icon(
                        onPressed: () => _loadClearances(refresh: true),
                        icon: const Icon(Icons.refresh_rounded, size: 15),
                        label: const Text('Try Again', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ];
    }

    if (state is ClearanceLoaded) {
      if (state.clearances.isEmpty) {
        return [
          SliverToBoxAdapter(
            child: _buildEmptyStateCard(),
          ),
        ];
      }

      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
            child: _buildClearanceList(state),
          ),
        ),
        // Always shown. It used to disappear when there was nothing to list, so a student with
        // no recorded terms -- or a lookup that failed -- saw a screen with no sign the section
        // existed at all.
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            child: _buildPaymentStatement(context, state),
          ),
        ),
      ];
    }

    return [];
  }

  // ── Clearance List (one row per term) ──────────────────────────────────────

  Widget _buildClearanceList(ClearanceLoaded state) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 800),
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            children: [
              for (var i = 0; i < state.clearances.length; i++) ...[
                if (i > 0)
                  const Divider(
                      height: 1, thickness: 1, color: AppColors.border),
                _buildClearanceRow(state.clearances[i]),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildClearanceRow(GradeClearanceModel item) {
    final dateFormat = DateFormat('MMM d, yyyy');

    final String detail;
    if (item.isCleared) {
      detail = [
        if (item.clearedByUserName != null)
          'Cleared by ${item.clearedByUserName}',
        if (item.clearedAt != null)
          dateFormat.format(item.clearedAt!.toLocal()),
      ].join(' · ');
    } else {
      detail = 'Settle requirements with the Registrar';
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.termLabel ?? 'Academic Term',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                if (detail.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    detail,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          item.isCleared
              ? StatusBadge.success(label: 'Cleared')
              : StatusBadge.danger(label: 'Withheld'),
        ],
      ),
    );
  }

  // ── Payment Statement ──────────────────────────────────────────────────────

  /// The student's own copy of the statement the Accounting Office prints.
  ///
  /// Same columns, same wording, same closing line as `payment_pdf.dart` in the registrar app,
  /// because a student who reads one thing here and is handed another at the counter has been
  /// given two answers. It shows no amounts, and says so, since the system holds none.
  Widget _buildPaymentStatement(BuildContext context, ClearanceLoaded state) {
    final isPhone = MediaQuery.sizeOf(context).width < 700;
    final notes = state.payments.where((p) => (p.note ?? '').trim().isNotEmpty).toList();

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 800),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Payment Status',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            const Text(
              'Recorded by the Accounting Office',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 10),
            Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border),
              ),
              child: state.payments.isEmpty
                  ? _paymentNotice(state.paymentsFailed)
                  : isPhone
                      ? _paymentCards(state.payments)
                      : _paymentTable(state.payments),
            ),
            for (final p in notes) ...[
              const SizedBox(height: 8),
              Text(
                '${p.termLabel ?? 'This term'}: ${p.note!.trim()}',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
            const SizedBox(height: 10),
            const Text(
              'This statement records what has been settled. It is not a receipt and shows no '
              'amounts; for balances, see the Accounting Office.',
              style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  /// What stands in for the statement when there is no row to show.
  Widget _paymentNotice(bool failed) {
    return Padding(
      key: ValueKey(failed ? 'payment_failed' : 'payment_empty'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            failed ? Icons.error_outline_rounded : Icons.info_outline_rounded,
            size: 18,
            color: failed ? AppColors.error : AppColors.textSecondary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              failed
                  ? 'Your payment status could not be loaded right now. Pull down or press '
                      'refresh to try again.'
                  : 'The Accounting Office has not recorded a payment status for you yet.',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textPrimary,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The wide layout: the office's five columns, in the office's order.
  Widget _paymentTable(List<StudentPaymentStatusModel> rows) {
    const head = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: AppColors.textPrimary,
    );
    const cell = TextStyle(fontSize: 12, color: AppColors.textPrimary);

    return Table(
      columnWidths: const {
        0: FlexColumnWidth(2.2),
        1: FlexColumnWidth(1.8),
        2: FlexColumnWidth(2.2),
        3: FlexColumnWidth(1.6),
        4: FlexColumnWidth(2.2),
      },
      children: [
        const TableRow(
          decoration: BoxDecoration(color: AppColors.borderSubtle),
          children: [
            _StatementCell('Term', style: head),
            _StatementCell('Status', style: head),
            _StatementCell('Form of payment', style: head),
            _StatementCell('Enrollment fee', style: head),
            _StatementCell('Recorded by', style: head),
          ],
        ),
        for (final p in rows)
          TableRow(
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.border)),
            ),
            children: [
              // The key goes on a cell, not the TableRow: a TableRow is configuration, not a
              // widget, so a key on it never reaches the tree for anything to find.
              _StatementCell(
                p.termLabel ?? '-',
                style: cell,
                key: ValueKey('payment_row_${p.termId}'),
              ),
              _StatementCell(p.planLabel, style: cell),
              _StatementCell(p.paymentFormLabel, style: cell),
              _StatementCell(p.enrollmentFeeLabel, style: cell),
              _StatementCell(p.recordedByName ?? '-', style: cell),
            ],
          ),
      ],
    );
  }

  /// The phone layout. Five columns do not fit a 375px screen, and the testers read this on
  /// their phones -- so each term becomes a block with its fields labelled.
  Widget _paymentCards(List<StudentPaymentStatusModel> rows) {
    return Column(
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0)
            const Divider(height: 1, thickness: 1, color: AppColors.border),
          Padding(
            key: ValueKey('payment_row_${rows[i].termId}'),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  rows[i].termLabel ?? 'Academic Term',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                _statementField('Status', rows[i].planLabel),
                _statementField('Form of payment', rows[i].paymentFormLabel),
                _statementField('Enrollment fee', rows[i].enrollmentFeeLabel),
                _statementField('Recorded by', rows[i].recordedByName ?? '-'),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _statementField(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 132,
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            Expanded(
              child: Text(
                value,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      );

  // ── Empty State ────────────────────────────────────────────────────────────

  Widget _buildEmptyStateCard() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.border),
          ),
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.history_toggle_off_rounded,
                size: 46,
                color: AppColors.textMuted,
              ),
              SizedBox(height: 12),
              Text(
                'No clearance records found',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              SizedBox(height: 6),
              Text(
                'You have no clearance records initialized yet. Clearance records will appear here once terms are audited by the Registrar.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One cell of the wide statement table, padded like the office's printed one.
class _StatementCell extends StatelessWidget {
  final String text;
  final TextStyle style;

  const _StatementCell(this.text, {required this.style, super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        child: Text(text, style: style),
      );
}
