import 'package:flutter_bloc/flutter_bloc.dart';
import '../models/enrollment_models.dart';
import '../models/setup_models.dart';
import '../repositories/enrollment_repository.dart';
import '../utils/error_handler.dart';

// Events
abstract class ApplicationsEvent {}

class LoadApplications extends ApplicationsEvent {
  final String? statusFilter; // null, 'pending', 'approved', 'rejected', 'active', 'confirmed', 'withdrawn'
  final EnrollmentListFilters filters;
  LoadApplications({this.statusFilter, this.filters = const EnrollmentListFilters()});
}

class ViewApplicationDetail extends ApplicationsEvent {
  final String applicationId;
  ViewApplicationDetail(this.applicationId);
}

class ClearApplicationDetail extends ApplicationsEvent {}

class ApproveApplicationEvent extends ApplicationsEvent {
  final String applicationId;
  final int? yearLevel;

  /// Why they are approved before Accounting recorded the enrollment fee; null when not needed.
  final String? unpaidFeeReason;
  ApproveApplicationEvent(this.applicationId, {this.yearLevel, this.unpaidFeeReason});
}

class RejectApplicationEvent extends ApplicationsEvent {
  final String applicationId;
  final String? reason;
  RejectApplicationEvent(this.applicationId, {this.reason});
}

/// Confirm this term's enrollment: the step that produces the Enrollment Sheet.
class ConfirmEnrollmentEvent extends ApplicationsEvent {
  final String applicationId;

  /// Why they are enrolled before Accounting recorded the enrollment fee; null when not needed.
  final String? unpaidFeeReason;
  ConfirmEnrollmentEvent(this.applicationId, {this.unpaidFeeReason});
}

/// Withdraw this term's enrollment. The student keeps their account.
class WithdrawEnrollmentEvent extends ApplicationsEvent {
  final String applicationId;
  final String? reason;
  WithdrawEnrollmentEvent(this.applicationId, {this.reason});
}

// States
abstract class ApplicationsState {}

class ApplicationsInitial extends ApplicationsState {}

class ApplicationsLoading extends ApplicationsState {}

class ApplicationsLoaded extends ApplicationsState {
  final List<EnrollmentApplicationModel> applications;
  final String? statusFilter;
  final EnrollmentListFilters filters;
  final EnrollmentApplicationModel? selectedDetail;
  final bool isDetailLoading;
  final bool isActionInProgress;
  final List<AcademicProgramModel> programs;
  final List<AcademicTermModel> terms;

  ApplicationsLoaded({
    required this.applications,
    this.statusFilter,
    this.filters = const EnrollmentListFilters(),
    this.selectedDetail,
    this.isDetailLoading = false,
    this.isActionInProgress = false,
    this.programs = const [],
    this.terms = const [],
  });

  ApplicationsLoaded copyWith({
    List<EnrollmentApplicationModel>? applications,
    String? statusFilter,
    EnrollmentApplicationModel? selectedDetail,
    bool? clearSelectedDetail,
    bool? isDetailLoading,
    bool? isActionInProgress,
    List<AcademicProgramModel>? programs,
    List<AcademicTermModel>? terms,
    EnrollmentListFilters? filters,
  }) {
    return ApplicationsLoaded(
      applications: applications ?? this.applications,
      statusFilter: statusFilter ?? this.statusFilter,
      filters: filters ?? this.filters,
      selectedDetail: clearSelectedDetail == true
          ? null
          : (selectedDetail ?? this.selectedDetail),
      isDetailLoading: isDetailLoading ?? this.isDetailLoading,
      isActionInProgress: isActionInProgress ?? this.isActionInProgress,
      programs: programs ?? this.programs,
      terms: terms ?? this.terms,
    );
  }
}

class ApplicationsActionSuccess extends ApplicationsLoaded {
  final String message;
  ApplicationsActionSuccess({
    required this.message,
    required super.applications,
    super.statusFilter,
    super.filters,
    super.selectedDetail,
    super.programs,
    super.terms,
  });
}

/// An Approve, Reject, Confirm or Withdraw the server refused. The list stays loaded, so the
/// next action works; an [ApplicationsError] here used to leave every button doing nothing
/// until Refresh, because each action starts only from a loaded list.
class ApplicationsActionFailure extends ApplicationsLoaded {
  final String message;
  ApplicationsActionFailure({
    required this.message,
    required super.applications,
    super.statusFilter,
    super.filters,
    super.selectedDetail,
    super.programs,
    super.terms,
  });

  factory ApplicationsActionFailure.from(ApplicationsLoaded s, String message) => ApplicationsActionFailure(
        message: message,
        applications: s.applications,
        statusFilter: s.statusFilter,
        filters: s.filters,
        selectedDetail: s.selectedDetail,
        programs: s.programs,
        terms: s.terms,
      );
}

class ApplicationsError extends ApplicationsState {
  final String message;
  final List<EnrollmentApplicationModel>? applications;
  final String? statusFilter;
  final List<AcademicProgramModel>? programs;
  final List<AcademicTermModel>? terms;

  final EnrollmentListFilters filters;

  ApplicationsError(this.message,
      {this.applications,
      this.statusFilter,
      this.filters = const EnrollmentListFilters(),
      this.programs,
      this.terms});
}

// Bloc
class ApplicationsBloc extends Bloc<ApplicationsEvent, ApplicationsState> {
  final EnrollmentRepository _enrollmentRepo;
  final AcademicSetupRepository _setupRepo;

  ApplicationsBloc(this._enrollmentRepo, this._setupRepo)
      : super(ApplicationsInitial()) {
    on<LoadApplications>(_onLoadApplications);
    on<ViewApplicationDetail>(_onViewApplicationDetail);
    on<ClearApplicationDetail>(_onClearApplicationDetail);
    on<ApproveApplicationEvent>(_onApproveApplication);
    on<RejectApplicationEvent>(_onRejectApplication);
    on<ConfirmEnrollmentEvent>(_onConfirmEnrollment);
    on<WithdrawEnrollmentEvent>(_onWithdrawEnrollment);
  }

  /// Confirming and withdrawing differ only in the call and the words, so they share a body.
  /// Both reload the list through _fetch, which keeps whatever she had filtered to.
  Future<void> _runAction(
    Emitter<ApplicationsState> emit,
    Future<void> Function() action,
    String successMessage,
  ) async {
    if (state is! ApplicationsLoaded) return;
    final current = state as ApplicationsLoaded;

    emit(current.copyWith(isActionInProgress: true));
    try {
      await action();
      emit(ApplicationsActionSuccess(
        message: successMessage,
        applications: await _fetch(current.statusFilter, current.filters),
        statusFilter: current.statusFilter,
        filters: current.filters,
        programs: current.programs,
        terms: current.terms,
      ));
    } catch (e, st) {
      emit(ApplicationsActionFailure.from(current, getFriendlyErrorMessage(e, st)));
    }
  }

  Future<void> _onConfirmEnrollment(
          ConfirmEnrollmentEvent event, Emitter<ApplicationsState> emit) =>
      _runAction(
        emit,
        () => _enrollmentRepo.confirmEnrollment(event.applicationId, unpaidFeeReason: event.unpaidFeeReason),
        'Enrollment confirmed. The Enrollment Sheet can be printed now.',
      );

  Future<void> _onWithdrawEnrollment(
          WithdrawEnrollmentEvent event, Emitter<ApplicationsState> emit) =>
      _runAction(
        emit,
        () => _enrollmentRepo.withdrawEnrollment(event.applicationId, reason: event.reason),
        'Enrollment withdrawn. The student keeps their account.',
      );

  /// One place that turns the chosen filters into a request, so a reload after an action
  /// cannot quietly drop them and show her a list she did not ask for.
  Future<List<EnrollmentApplicationModel>> _fetch(String? status, EnrollmentListFilters f) =>
      _enrollmentRepo.getApplications(
        status,
        schoolYear: f.schoolYear,
        semester: f.semester,
        yearLevel: f.yearLevel,
        isReturning: f.isReturning,
        programId: f.programId,
        enrollmentFeePaid: f.enrollmentFeePaid,
        confirmedFrom: f.confirmedFrom,
        confirmedTo: f.confirmedTo,
        search: f.search,
      );

  Future<void> _onLoadApplications(
      LoadApplications event, Emitter<ApplicationsState> emit) async {
    emit(ApplicationsLoading());
    try {
      final results = await Future.wait([
        _fetch(event.statusFilter, event.filters),
        _setupRepo.getPrograms(),
        _setupRepo.getTerms(),
      ]);

      emit(ApplicationsLoaded(
        applications: results[0] as List<EnrollmentApplicationModel>,
        statusFilter: event.statusFilter,
        filters: event.filters,
        programs: results[1] as List<AcademicProgramModel>,
        terms: results[2] as List<AcademicTermModel>,
      ));
    } catch (e, st) {
      // What was asked for goes with it, so trying again asks for the same list.
      emit(ApplicationsError(getFriendlyErrorMessage(e, st),
          statusFilter: event.statusFilter, filters: event.filters));
    }
  }

  Future<void> _onViewApplicationDetail(
      ViewApplicationDetail event, Emitter<ApplicationsState> emit) async {
    if (state is! ApplicationsLoaded) return;
    final current = state as ApplicationsLoaded;

    emit(current.copyWith(isDetailLoading: true));
    try {
      final detail = await _enrollmentRepo.getApplicationById(event.applicationId);
      emit(current.copyWith(selectedDetail: detail, isDetailLoading: false));
    } catch (e) {
      emit(current.copyWith(isDetailLoading: false));
    }
  }

  void _onClearApplicationDetail(
      ClearApplicationDetail event, Emitter<ApplicationsState> emit) {
    if (state is! ApplicationsLoaded) return;
    emit((state as ApplicationsLoaded).copyWith(clearSelectedDetail: true));
  }

  Future<void> _onApproveApplication(
      ApproveApplicationEvent event, Emitter<ApplicationsState> emit) async {
    if (state is! ApplicationsLoaded) return;
    final current = state as ApplicationsLoaded;

    emit(current.copyWith(isActionInProgress: true));
    try {
      await _enrollmentRepo.approveApplication(event.applicationId,
          yearLevel: event.yearLevel, unpaidFeeReason: event.unpaidFeeReason);
      final updatedList = await _fetch(current.statusFilter, current.filters);
      emit(ApplicationsActionSuccess(
        message: 'Application approved successfully.',
        applications: updatedList,
        statusFilter: current.statusFilter,
        filters: current.filters,
        programs: current.programs,
        terms: current.terms,
      ));
    } catch (e, st) {
      emit(ApplicationsActionFailure.from(current, getFriendlyErrorMessage(e, st)));
    }
  }

  Future<void> _onRejectApplication(
      RejectApplicationEvent event, Emitter<ApplicationsState> emit) async {
    if (state is! ApplicationsLoaded) return;
    final current = state as ApplicationsLoaded;

    emit(current.copyWith(isActionInProgress: true));
    try {
      await _enrollmentRepo.rejectApplication(event.applicationId,
          reason: event.reason);
      final updatedList = await _fetch(current.statusFilter, current.filters);
      emit(ApplicationsActionSuccess(
        message: 'Application rejected successfully.',
        applications: updatedList,
        statusFilter: current.statusFilter,
        filters: current.filters,
        programs: current.programs,
        terms: current.terms,
      ));
    } catch (e, st) {
      emit(ApplicationsActionFailure.from(current, getFriendlyErrorMessage(e, st)));
    }
  }
}
