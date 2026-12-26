import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import '../models/enrollment_models.dart';
import '../models/setup_models.dart';
import '../repositories/enrollment_repository.dart';
import '../utils/error_handler.dart';

// Events
abstract class ResponsesEvent {}

class LoadResponses extends ResponsesEvent {}

class ProcessResponseSubmitted extends ResponsesEvent {
  final String responseId;
  final int programId;
  final String termId;
  final EnrollmentFormModel form;
  final List<ContactModel> contacts;

  final _done = Completer<String?>();

  /// Null once the application is made, or the reason it was refused. The Process window waits
  /// for this before it closes.
  Future<String?> get result => _done.future;

  void finish([String? refused]) {
    if (!_done.isCompleted) _done.complete(refused);
  }

  ProcessResponseSubmitted({
    required this.responseId,
    required this.programId,
    required this.termId,
    required this.form,
    required this.contacts,
  });
}

// States
abstract class ResponsesState {}

class ResponsesInitial extends ResponsesState {}

class ResponsesLoading extends ResponsesState {}

class ResponsesLoaded extends ResponsesState {
  final List<EnrollmentResponseModel> responses;
  final List<AcademicProgramModel> programs;
  final List<AcademicTermModel> terms;

  ResponsesLoaded({
    required this.responses,
    required this.programs,
    required this.terms,
  });
}

class ResponsesSubmitting extends ResponsesLoaded {
  ResponsesSubmitting({
    required super.responses,
    required super.programs,
    required super.terms,
  });
}

class ResponsesActionSuccess extends ResponsesLoaded {
  final String message;
  ResponsesActionSuccess({
    required this.message,
    required super.responses,
    required super.programs,
    required super.terms,
  });
}

class ResponsesError extends ResponsesState {
  final String message;
  final List<EnrollmentResponseModel>? responses;
  final List<AcademicProgramModel>? programs;
  final List<AcademicTermModel>? terms;

  ResponsesError(this.message, {this.responses, this.programs, this.terms});
}

// Bloc
class ResponsesBloc extends Bloc<ResponsesEvent, ResponsesState> {
  final EnrollmentRepository _enrollmentRepo;
  final AcademicSetupRepository _setupRepo;

  /// The list as last read. A form can be sent while the page is reloading behind the window,
  /// when the state itself holds no list.
  ResponsesLoaded? _last;

  ResponsesBloc(this._enrollmentRepo, this._setupRepo)
      : super(ResponsesInitial()) {
    on<LoadResponses>(_onLoadResponses);
    on<ProcessResponseSubmitted>(_onProcessResponseSubmitted);
  }

  Future<void> _onLoadResponses(
      LoadResponses event, Emitter<ResponsesState> emit) async {
    emit(ResponsesLoading());
    try {
      final results = await Future.wait([
        _enrollmentRepo.getUnprocessedResponses(),
        _setupRepo.getPrograms(),
        _setupRepo.getTerms(),
      ]);

      final loaded = ResponsesLoaded(
        responses: results[0] as List<EnrollmentResponseModel>,
        programs: results[1] as List<AcademicProgramModel>,
        terms: results[2] as List<AcademicTermModel>,
      );
      _last = loaded;
      emit(loaded);
    } catch (e, st) {
      emit(ResponsesError(getFriendlyErrorMessage(e, st)));
    }
  }

  Future<void> _onProcessResponseSubmitted(
      ProcessResponseSubmitted event, Emitter<ResponsesState> emit) async {
    ResponsesLoaded current() {
      final s = state;
      return s is ResponsesLoaded
          ? s
          : _last ?? ResponsesLoaded(responses: const [], programs: const [], terms: const []);
    }

    final before = current();
    emit(ResponsesSubmitting(
      responses: before.responses,
      programs: before.programs,
      terms: before.terms,
    ));

    try {
      await _enrollmentRepo.createApplication(
        responseId: event.responseId,
        programId: event.programId,
        termId: event.termId,
        form: event.form,
        contacts: event.contacts,
      );
    } catch (e, st) {
      // Refused: the list stays as it was, and the window shows why.
      final now = current();
      emit(ResponsesLoaded(responses: now.responses, programs: now.programs, terms: now.terms));
      event.finish(getFriendlyErrorMessage(e, st));
      return;
    }

    // It is made. A list that cannot be read again now is not a reason to call it refused.
    List<EnrollmentResponseModel> responses;
    try {
      responses = await _enrollmentRepo.getUnprocessedResponses();
    } catch (_) {
      responses = current().responses.where((r) => r.responseId != event.responseId).toList();
    }
    final now = current();
    final success = ResponsesActionSuccess(
      message: 'Application created. It is now Pending.',
      responses: responses,
      programs: now.programs,
      terms: now.terms,
    );
    _last = success;
    emit(success);
    event.finish();
  }
}
