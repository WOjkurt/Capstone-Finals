/// Setup's tables fit the page on a laptop: no sideways scrolling and no overflow, at the page
/// width a 1280, a 1366 and a 1920 screen leave after the sidebar. Measured in Inter, the app's
/// font -- the test font draws every letter as a full square and would measure twice as wide.
library;

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sis_registrar_app/blocs/setup_bloc.dart';
import 'package:sis_registrar_app/injection.dart';
import 'package:sis_registrar_app/models/setup_models.dart';
import 'package:sis_registrar_app/repositories/class_repository.dart';
import 'package:sis_registrar_app/repositories/curriculum_repository.dart';
import 'package:sis_registrar_app/services/auth_service.dart';
import "dart:io";
import "package:flutter/services.dart";
import 'package:sis_registrar_app/theme/app_theme.dart';
import 'package:sis_registrar_app/views/setup_view.dart';

class _Auth implements AuthService {
  @override
  Future<Map<String, String>> getAuthHeaders() async => {'Authorization': 'Bearer t'};
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Bloc extends Bloc<SetupEvent, SetupState> implements SetupBloc {
  _Bloc(super.s) {
    on<SetupEvent>((e, emit) {});
  }
}

const programs = [
  AcademicProgramModel(programId: 1, programCode: 'BTVTED-MT', programName: 'Bachelor of Technical-Vocational Teacher Education', major: 'Mechanical Technology'),
  AcademicProgramModel(programId: 2, programCode: 'BSIT', programName: 'Bachelor of Science in Information Technology'),
  AcademicProgramModel(programId: 3, programCode: 'ABREPC', programName: 'Bachelor of Arts major in Religious Education & Pastoral Communication'),
];

final terms = [
  for (final (i, sy) in ['2026-2027', '2025-2026'].indexed)
    AcademicTermModel(termId: 't$i', schoolYear: sy, semester: 1, isActive: i == 0),
];

final subjects = [
  for (var i = 0; i < 6; i++)
    SubjectModel(subjectId: 's$i', subjectCode: 'IT 10${i}A', subjectTitle: 'Introduction to Human Computer Interactions and Design', lecUnits: 3, labUnits: 1, lecHours: 3, labHours: 3, programId: 2, programCode: 'BSIT', yearLevel: 1, defaultSemester: 1),
];

Future<void> loadInter() async {
  final loader = FontLoader('Inter');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    final bytes = File('assets/fonts/Inter-$w.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

void main() {
  setUpAll(loadInter);
  for (final width in [1118.0, 1032.0, 1672.0]) {
    // 22 is Subjects with the Prerequisites panel open.
    for (final tab in [0, 1, 2, 3, 6, 22]) {
      testWidgets('Setup tab $tab fits a ${width.toInt()}px page', (tester) async {
        await getIt.reset();
        final cur = MockClient((req) async => http.Response(jsonEncode([
              for (final (i, p) in programs.indexed)
                {'curriculumID': 'k$i', 'programID': p.programId, 'programCode': p.programCode, 'name': 'CHED Memorandum Order No. 25 curriculum',
                 'effectiveFromYear': 2023, 'effectiveSchoolYear': '2023-2024', 'subjectCount': 65, 'studentCount': 140, 'isNewest': true},
            ]), 200));
        getIt.registerSingleton<CurriculumRepository>(CurriculumRepository(_Auth(), client: cur));
        final client = MockClient((req) async => http.Response(jsonEncode([
              for (var i = 0; i < 4; i++)
                {
                  'classId': 'c$i', 'subjectId': 's', 'subjectCode': 'CHEM 01A', 'subjectTitle': 'Chemistry for Engineers, Lecture and Laboratory',
                  'teacherName': 'Tolentino, Maria Amor E.', 'termId': 't0', 'className': 'BSME 1A', 'enrolledCount': 31,
                  'programCode': 'BTVTED-MT', 'units': 3,
                  'schedules': [
                    {'scheduleId': 'x', 'classId': 'c$i', 'daysOfWeek': 'TTH', 'startTime': '07:30', 'endTime': '09:00', 'room': 'Field'},
                    {'scheduleId': 'y', 'classId': 'c$i', 'daysOfWeek': 'F', 'startTime': '13:00', 'endTime': '16:00', 'room': 'Chem Lab 2'},
                  ],
                }
            ]), 200));
        getIt.registerSingleton<AuthService>(_Auth());
        getIt.registerSingleton<ClassRepository>(ClassRepository(_Auth(), client));
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        final bloc = _Bloc(SetupState(activeTab: tab == 22 ? 2 : tab, programs: programs, terms: terms, subjects: subjects, selectedTermIdForClasses: 't0', selectedSubjectForPrereqs: tab == 22 ? subjects.first : null));
        await tester.pumpWidget(MaterialApp(theme: AppTheme.lightTheme, home: BlocProvider<SetupBloc>.value(value: bloc, child: const SetupView())));
        await tester.pumpAndSettle();
        final over = [
          for (final s in tester.stateList<ScrollableState>(find.byType(Scrollable)))
            if (s.position.axis == Axis.horizontal && s.position.maxScrollExtent > 0) s.position.maxScrollExtent,
        ];
        expect(over, isEmpty, reason: 'scrolls sideways by $over px');
        expect(tester.takeException(), isNull);
      });
    }
  }
}
