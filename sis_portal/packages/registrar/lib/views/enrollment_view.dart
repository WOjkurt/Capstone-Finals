import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../blocs/applications_bloc.dart';
import '../blocs/dashboard_bloc.dart';
import '../blocs/link_accounts_bloc.dart';
import '../blocs/responses_bloc.dart';
import '../models/enrollment_models.dart';
import '../theme/app_theme.dart';
import 'applications_view.dart';
import 'responses_view.dart';

/// Enrollment, on one page.
///
/// This used to be three numbered tabs -- form responses, applications, creating logins --
/// which is how the work was built rather than how it is done. A student is one row moving
/// through stages, and the office reads the list that way: who came in, who is waiting on the
/// Registrar, who still needs a login, who is enrolled. Three tabs meant checking three places
/// to answer one question, and a student halfway through was invisible in two of them.
///
/// The actions did not change, only where they are: each row offers the step it is actually
/// ready for.
class EnrollmentView extends StatefulWidget {
  /// Set by the dashboard's cards, which each open this list on one status.
  final EnrollmentLink? link;

  /// Opens one student's record from a row that has an account. The page itself cannot change
  /// which page is showing, so the layout passes this down.
  final void Function(String userId, String name)? onOpenStudent;

  const EnrollmentView({super.key, this.link, this.onOpenStudent});

  @override
  State<EnrollmentView> createState() => _EnrollmentViewState();
}

class _EnrollmentViewState extends State<EnrollmentView> {
  @override
  void initState() {
    super.initState();
    // The page shows responses and applications together, so both have to be loaded for it,
    // not one per tab as before.
    final responses = context.read<ResponsesBloc>();
    if (responses.state is! ResponsesLoaded) responses.add(LoadResponses());
  }

  void _refresh() {
    context.read<ResponsesBloc>().add(LoadResponses());
    _refreshApplications();
  }

  void _refreshApplications() {
    final state = context.read<ApplicationsBloc>().state;
    context.read<ApplicationsBloc>().add(LoadApplications(
          statusFilter: state is ApplicationsLoaded ? state.statusFilter : null,
          filters: state is ApplicationsLoaded ? state.filters : const EnrollmentListFilters(),
        ));
    context.read<DashboardBloc>().add(LoadDashboardData());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.scaffoldBg,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // No header of its own any more: the list owns the title row, because the status chips
          // and Export belong on it and only the list knows which chip is on.
          Expanded(
            child: MultiBlocListener(
              listeners: [
                BlocListener<ResponsesBloc, ResponsesState>(
                  listenWhen: (a, b) => b is ResponsesActionSuccess,
                  listener: (context, state) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text((state as ResponsesActionSuccess).message),
                      backgroundColor: AppColors.success,
                    ));
                    // The response is an application now, so its row comes from the other list. The
                    // responses themselves were read again when it was processed.
                    _refreshApplications();
                  },
                ),
                BlocListener<LinkAccountsBloc, LinkAccountsState>(
                  listenWhen: (a, b) => b is LinkAccountsActionSuccess || b is LinkAccountsError,
                  listener: (context, state) {
                    final messenger = ScaffoldMessenger.of(context);
                    if (state is LinkAccountsActionSuccess) {
                      messenger.showSnackBar(SnackBar(
                        content: Text(state.message),
                        backgroundColor: AppColors.success,
                      ));
                      // The row has moved on, so the list it sits in has to be re-read.
                      _refresh();
                    } else if (state is LinkAccountsError) {
                      messenger.showSnackBar(SnackBar(
                        content: Text(state.message),
                        backgroundColor: AppColors.error,
                      ));
                    }
                  },
                ),
              ],
              child: BlocBuilder<ResponsesBloc, ResponsesState>(
                builder: (context, responsesState) {
                  final pending = responsesState is ResponsesLoaded
                      ? responsesState.responses
                      : const <EnrollmentResponseModel>[];
                  final programs =
                      responsesState is ResponsesLoaded ? responsesState.programs : const [];
                  final terms = responsesState is ResponsesLoaded ? responsesState.terms : const [];

                  return BlocBuilder<LinkAccountsBloc, LinkAccountsState>(
                    builder: (context, linkState) => ApplicationsView(
                      pendingResponses: pending,
                      onProcessResponse: (r) => openProcessResponseDialog(
                        context,
                        r,
                        programs.cast(),
                        terms.cast(),
                      ),
                      onCreateLogin: (applicationId, email) => context
                          .read<LinkAccountsBloc>()
                          .add(LinkAccountSubmitted(applicationId, email)),
                      headerTitle: 'Enrollment',
                      onRefreshAll: _refresh,
                      creatingLoginFor:
                          linkState is LinkAccountsLoaded ? linkState.linkingApplicationId : null,
                      onOpenStudent: widget.onOpenStudent,
                      link: widget.link,
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
