// O4 (batch 3): a report that failed to load left the previous one printable and downloadable
// under the new report's title.
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sis_registrar_app/injection.dart';
import 'package:sis_registrar_app/models/setup_models.dart';
import 'package:sis_registrar_app/repositories/enrollment_repository.dart';
import 'package:sis_registrar_app/repositories/report_repository.dart';
import 'package:sis_registrar_app/services/auth_service.dart';
import 'package:sis_registrar_app/utils/file_download.dart';
import 'package:sis_registrar_app/views/reports_view.dart';

class _Auth implements AuthService {
  @override
  Future<Map<String, String>> getAuthHeaders() async => {};
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Setup implements AcademicSetupRepository {
  @override
  Future<List<AcademicTermModel>> getTerms() async => [
        AcademicTermModel.fromJson({'termID': 't', 'schoolYear': '2026-2027', 'semester': 1, 'isActive': true}),
      ];
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  testWidgets('a report that fails to load cannot be downloaded as the previous one', (tester) async {
    await getIt.reset();
    final downloads = <(String, Uint8List)>[];
    downloadFile = (bytes, name, _) => downloads.add((name, bytes));
    getIt.registerSingleton<AcademicSetupRepository>(_Setup());
    getIt.registerSingleton<ReportRepository>(ReportRepository(
        _Auth(),
        client: MockClient((q) async => q.url.path.endsWith('enrollment-summary')
            ? http.Response(
                jsonEncode([
                  {'programCode': 'BSIT', 'yearLevel': 1, 'enrolledStudents': 40, 'pendingOnlyStudents': 2}
                ]),
                200)
            : http.Response('{"message":"down"}', 500))));
    await tester.binding.setSurfaceSize(const Size(1500, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: ReportsView()));
    await tester.pumpAndSettle();

    Finder button(String key) => find.byKey(ValueKey(key));
    expect(tester.widget<ButtonStyleButton>(button('download_csv_button')).onPressed, isNotNull);

    await tester.tap(find.text('Failed students'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Something went wrong on our end'), findsOneWidget);
    expect(find.byKey(const ValueKey('load_retry_button')), findsOneWidget);
    expect(tester.widget<ButtonStyleButton>(button('download_csv_button')).onPressed, isNull);
    expect(downloads, isEmpty);
    await getIt.reset();
  });
}
