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
                _buildClearanceRow(context, state, state.clearances[i]),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildClearanceRow(
    BuildContext context,
    ClearanceLoaded state,
    GradeClearanceModel item,
  ) {
    final dateFormat = DateFormat('MMM d, yyyy');
    final payment = state.paymentFor(item.termId);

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

    // Only a term Accounting has recorded something for opens. A row that opens onto "nothing
    // recorded" teaches the student that tapping is pointless, and they stop tapping the rows
    // that do have something.
    final row = Padding(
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
          if (payment != null) ...[
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right_rounded,
                size: 20, color: AppColors.textSecondary),
          ],
        ],
      ),
    );

    if (payment == null) return row;

    return InkWell(
      key: ValueKey('clearance_row_${item.termId}'),
      onTap: () => _showPaymentSheet(context, item, payment),
      child: row,
    );
  }

  /// What Accounting recorded for one term.
  ///
  /// It says outright that no amount is held here. Students asked to see this so they could
  /// check a zero balance before enrolling, and this screen cannot tell them that -- so it says
  /// which office can, rather than letting "Paid in full" be read as a cleared account.
  void _showPaymentSheet(
    BuildContext context,
    GradeClearanceModel item,
    StudentPaymentStatusModel payment,
  ) {
    final dateFormat = DateFormat('MMM d, yyyy');
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                payment.termLabel ?? item.termLabel ?? 'Academic Term',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              const Text(
                'Recorded by the Accounting Office',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 16),
              _sheetRow('Payment', payment.paymentFormLabel),
              _sheetRow('Plan', payment.planLabel),
              _sheetRow(
                'Enrollment fee',
                payment.enrollmentFeePaid ? 'Settled' : 'Not yet settled',
              ),
              if (payment.recordedAt != null)
                _sheetRow('Recorded',
                    dateFormat.format(payment.recordedAt!.toLocal())),
              if (payment.updatedAt != null)
                _sheetRow('Last updated',
                    dateFormat.format(payment.updatedAt!.toLocal())),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.primaryLight,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'This is what the office has recorded, not a statement of account. '
                  'For your balance, ask the Accounting Office.',
                  style: TextStyle(fontSize: 12, color: AppColors.textPrimary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sheetRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 128,
              child: Text(
                label,
                style: const TextStyle(
                    fontSize: 13, color: AppColors.textSecondary),
              ),
            ),
            Expanded(
              child: Text(
                value,
                style: const TextStyle(
                  fontSize: 13,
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
