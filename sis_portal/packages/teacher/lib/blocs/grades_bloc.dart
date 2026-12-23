import 'package:flutter_bloc/flutter_bloc.dart';
import '../models/class_models.dart';
import '../models/grading_models.dart';
import '../repositories/class_repository.dart';
import '../repositories/grades_repository.dart';
import '../utils/error_handler.dart';

// Events
abstract class GradesEvent {}

class LoadClassGradesSheetEvent extends GradesEvent {
  final ClassModel classItem;

  LoadClassGradesSheetEvent(this.classItem);
}

class SubmitSingleGradeRowEvent extends GradesEvent {
  final String studyLoadId;
  final double? midtermGrade;
  final double? finalGrade;
  final String studentName;

  SubmitSingleGradeRowEvent({
    required this.studyLoadId,
    this.midtermGrade,
    this.finalGrade,
    required this.studentName,
  });
}

class SubmitBatchGradesEvent extends GradesEvent {
  final SubmitGradeBatchModel batch;

  SubmitBatchGradesEvent(this.batch);
}

class ClearGradeSheetFeedbackEvent extends GradesEvent {}

// States
abstract class GradesState {}

class GradesInitial extends GradesState {}

class GradesSheetLoading extends GradesState {}

class GradesSheetLoaded extends GradesState {
  final ClassModel classItem;
  final List<ClassRosterItemModel> roster;
  final Map<String, GradeModel> grades;
  final String? savingRowStudyLoadId;
  final bool isSubmittingBatch;
  final GradeBatchResultModel? lastBatchResult;
  final String? actionSuccessMessage;
  final String? actionErrorMessage;

  GradesSheetLoaded({
    required this.classItem,
    required this.roster,
    required this.grades,
    this.savingRowStudyLoadId,
    this.isSubmittingBatch = false,
    this.lastBatchResult,
    this.actionSuccessMessage,
    this.actionErrorMessage,
  });

  GradesSheetLoaded copyWith({
    ClassModel? classItem,
    List<ClassRosterItemModel>? roster,
    Map<String, GradeModel>? grades,
    String? savingRowStudyLoadId,
    bool clearSavingRow = false,
    bool? isSubmittingBatch,
    GradeBatchResultModel? lastBatchResult,
    bool clearBatchResult = false,
    String? actionSuccessMessage,
    String? actionErrorMessage,
    bool clearFeedback = false,
  }) {
    return GradesSheetLoaded(
      classItem: classItem ?? this.classItem,
      roster: roster ?? this.roster,
      grades: grades ?? this.grades,
      savingRowStudyLoadId: clearSavingRow
          ? null
          : (savingRowStudyLoadId ?? this.savingRowStudyLoadId),
      isSubmittingBatch: isSubmittingBatch ?? this.isSubmittingBatch,
      lastBatchResult: clearBatchResult
          ? null
          : (lastBatchResult ?? this.lastBatchResult),
      actionSuccessMessage: clearFeedback
          ? null
          : (actionSuccessMessage ?? this.actionSuccessMessage),
      actionErrorMessage: clearFeedback
          ? null
          : (actionErrorMessage ?? this.actionErrorMessage),
    );
  }
}

class GradesSheetError extends GradesState {
  final String message;

  GradesSheetError(this.message);
}

// Bloc
class GradesBloc extends Bloc<GradesEvent, GradesState> {
  final ClassRepository _classRepo;
  final GradesRepository _gradesRepo;

  GradesBloc(this._classRepo, this._gradesRepo) : super(GradesInitial()) {
    on<LoadClassGradesSheetEvent>(_onLoadClassGradesSheet);
    on<SubmitSingleGradeRowEvent>(_onSubmitSingleGradeRow);
    on<SubmitBatchGradesEvent>(_onSubmitBatchGrades);
    on<ClearGradeSheetFeedbackEvent>(_onClearFeedback);
  }

  /// Each sheet load remembers its number. Changing class quickly used to let the slower,
  /// older answer land last, so the sheet could belong to another class than the picker said,
  /// and marks typed on it were submitted (and locked) for that other class.
  int _loadSeq = 0;

  /// The sheet now on screen, if it is still [classId]'s. A save that finishes after the
  /// teacher has moved to another class must not put the old class back on screen.
  GradesSheetLoaded? _sheetOf(String classId) {
    final s = state;
    return s is GradesSheetLoaded && s.classItem.classId == classId ? s : null;
  }

  Future<void> _onLoadClassGradesSheet(
      LoadClassGradesSheetEvent event, Emitter<GradesState> emit) async {
    final mine = ++_loadSeq;
    emit(GradesSheetLoading());
    try {
      final futures = await Future.wait([
        _classRepo.getClassRoster(event.classItem.classId),
        _gradesRepo.getClassGrades(event.classItem.classId),
      ]);
      if (mine != _loadSeq) return;

      final roster = futures[0] as List<ClassRosterItemModel>;
      final gradesList = futures[1] as List<GradeModel>;

      final gradesMap = <String, GradeModel>{
        for (final g in gradesList) g.studyLoadId: g,
      };

      emit(GradesSheetLoaded(
        classItem: event.classItem,
        roster: roster,
        grades: gradesMap,
      ));
    } catch (e, st) {
      if (mine != _loadSeq) return;
      emit(GradesSheetError(getFriendlyErrorMessage(e, st)));
    }
  }

  Future<void> _onSubmitSingleGradeRow(
      SubmitSingleGradeRowEvent event, Emitter<GradesState> emit) async {
    if (state is! GradesSheetLoaded) return;
    final current = state as GradesSheetLoaded;

    emit(current.copyWith(
      savingRowStudyLoadId: event.studyLoadId,
      clearFeedback: true,
      clearBatchResult: true,
    ));

    try {
      final savedGrade = await _gradesRepo.submitGrade(
        event.studyLoadId,
        midtermGrade: event.midtermGrade,
        finalGrade: event.finalGrade,
      );

      final latest = _sheetOf(current.classItem.classId);
      if (latest == null) return;
      final newGrades = Map<String, GradeModel>.from(latest.grades);
      newGrades[event.studyLoadId] = savedGrade;

      emit(latest.copyWith(
        grades: newGrades,
        clearSavingRow: true,
        actionSuccessMessage: 'Saved grade for ${event.studentName}.',
      ));
    } catch (e, st) {
      final latest = _sheetOf(current.classItem.classId);
      if (latest == null) return;
      emit(latest.copyWith(
        clearSavingRow: true,
        actionErrorMessage: getFriendlyErrorMessage(e, st),
      ));
    }
  }

  Future<void> _onSubmitBatchGrades(
      SubmitBatchGradesEvent event, Emitter<GradesState> emit) async {
    if (state is! GradesSheetLoaded) return;
    final current = state as GradesSheetLoaded;

    emit(current.copyWith(
      isSubmittingBatch: true,
      clearFeedback: true,
      clearBatchResult: true,
    ));

    try {
      final result = await _gradesRepo.submitGradeBatch(event.batch);

      final latest = _sheetOf(current.classItem.classId);
      if (latest == null) return;
      final newGrades = Map<String, GradeModel>.from(latest.grades);
      for (final g in result.succeeded) {
        newGrades[g.studyLoadId] = g;
      }

      emit(latest.copyWith(
        grades: newGrades,
        isSubmittingBatch: false,
        lastBatchResult: result,
      ));
    } catch (e, st) {
      final latest = _sheetOf(current.classItem.classId);
      if (latest == null) return;
      emit(latest.copyWith(
        isSubmittingBatch: false,
        actionErrorMessage: getFriendlyErrorMessage(e, st),
      ));
    }
  }

  void _onClearFeedback(
      ClearGradeSheetFeedbackEvent event, Emitter<GradesState> emit) {
    if (state is! GradesSheetLoaded) return;
    final current = state as GradesSheetLoaded;
    emit(current.copyWith(
      clearFeedback: true,
      clearBatchResult: true,
    ));
  }
}
