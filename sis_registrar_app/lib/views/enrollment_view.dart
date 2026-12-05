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
import 'widgets/page_header.dart';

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
  /// Kept so existing links into this page (from the dashboard and quick search) still work.
  /// There are no tabs to choose any more, so it only decides that this page opens.
  final ValueNotifier<int>? tab;

  /// Opens one student's record from a row that has an account. The page itself cannot change
  /// which page is showing, so the layout passes this down.
  final void Function(String userId, String name)? onOpenStudent;

  const EnrollmentView({super.key, this.tab, this.onOpenStudent});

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
          PageHeader(
            title: 'Enrollment',
            subtitle: 'Everyone enrolling this term, from the form they sent to the day it was confirmed.',
            onRefresh: _refresh,
          ),
          Expanded(
            child: BlocListener<LinkAccountsBloc, LinkAccountsState>(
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
                      showHeader: false,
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
                      creatingLoginFor:
                          linkState is LinkAccountsLoaded ? linkState.linkingApplicationId : null,
                      onOpenStudent: widget.onOpenStudent,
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
