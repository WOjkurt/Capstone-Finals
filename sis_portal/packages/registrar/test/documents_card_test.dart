import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sis_registrar_app/utils/error_handler.dart' show ApiException;
import 'package:sis_registrar_app/models/document_models.dart';
import 'package:sis_registrar_app/repositories/document_repository.dart';
import 'package:sis_registrar_app/views/widgets/documents_card.dart';

class FakeDocumentRepository implements DocumentRepository {
  final rows = <DocumentRequest>[];
  final calls = <String>[];

  /// Set to make the next call fail, for the paths where the office has to be told.
  String? failWith;

  @override
  Future<List<DocumentRequest>> forStudent(String userId) async => List.of(rows);

  @override
  Future<List<DocumentKindOption>> kinds() async => const [
        DocumentKindOption(DocumentKinds.transcriptOfRecords, 'Transcript of Records'),
        DocumentKindOption(DocumentKinds.certificateOfEnrollment, 'Certificate of Enrollment'),
      ];

  @override
  Future<DocumentRequest> record(
    String userId, {
    required String documentKind,
    String? requestedBy,
    String? purpose,
    int copies = 1,
    String? note,
    bool releaseNow = false,
    String? releaseNote,
  }) async {
    calls.add('record $documentKind by=${requestedBy ?? '-'} for=${purpose ?? '-'} x$copies released=$releaseNow');
    if (failWith != null) throw ApiException(statusCode: 400, message: failWith!);
    final row = DocumentRequest(
      requestId: 'r${rows.length + 1}',
      studentUserId: userId,
      documentKind: documentKind,
      documentLabel: documentKind == DocumentKinds.transcriptOfRecords
          ? 'Transcript of Records'
          : 'Certificate of Enrollment',
      requestedBy: requestedBy,
      purpose: purpose,
      copies: copies,
      note: note,
      recordedAt: DateTime(2026, 11, 28),
      recordedByName: 'Cita Lim',
      releasedAt: releaseNow ? DateTime(2026, 11, 28) : null,
      releasedByName: releaseNow ? 'Cita Lim' : null,
      isReleased: releaseNow,
    );
    rows.add(row);
    return row;
  }

  @override
  Future<DocumentRequest> release(String requestId, {String? note}) async {
    calls.add('release $requestId ${note ?? '-'}');
    final i = rows.indexWhere((r) => r.requestId == requestId);
    final r = rows[i];
    rows[i] = DocumentRequest(
      requestId: r.requestId,
      studentUserId: r.studentUserId,
      documentKind: r.documentKind,
      documentLabel: r.documentLabel,
      requestedBy: r.requestedBy,
      purpose: r.purpose,
      copies: r.copies,
      note: r.note,
      recordedAt: r.recordedAt,
      recordedByName: r.recordedByName,
      releasedAt: DateTime(2026, 11, 29),
      releasedByName: 'Dina Ong',
      releaseNote: note,
      isReleased: true,
    );
    return rows[i];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> pumpCard(WidgetTester tester, FakeDocumentRepository repo) async {
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: DocumentsCard(userId: 's1', repository: repo))));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a student nobody has asked about says so', (tester) async {
    await pumpCard(tester, FakeDocumentRepository());
    expect(find.text('No documents requested yet'), findsOneWidget);
  });

  testWidgets('recording a request that is collected later leaves it outstanding', (tester) async {
    final repo = FakeDocumentRepository();
    await pumpCard(tester, repo);

    await tester.tap(find.byKey(const ValueKey('record_document_button')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('requested_by_field')), 'the mother');
    await tester.enterText(find.byKey(const ValueKey('purpose_field')), 'for transfer to USC');
    // Untick "already handed over": they are coming back for it.
    await tester.tap(find.byKey(const ValueKey('release_now_checkbox')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('save_request_button')));
    await tester.pumpAndSettle();

    expect(repo.calls.single,
        'record ${DocumentKinds.transcriptOfRecords} by=the mother for=for transfer to USC x1 released=false');
    expect(find.text('1 document not yet released'), findsOneWidget);
    expect(find.textContaining('Asked Nov 28, 2026 by the mother for for transfer to USC'), findsOneWidget);
  });

  testWidgets('the counter case is one entry, already released', (tester) async {
    final repo = FakeDocumentRepository();
    await pumpCard(tester, repo);

    await tester.tap(find.byKey(const ValueKey('record_document_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('save_request_button')));
    await tester.pumpAndSettle();

    expect(repo.calls.single, contains('released=true'));
    expect(find.text('Documents: nothing outstanding'), findsOneWidget);
    // History is collapsed until asked for.
    expect(find.byKey(const ValueKey('released_document_r1')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('show_document_history')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('released_document_r1')), findsOneWidget);
  });

  testWidgets('more copies can be asked for, within reason', (tester) async {
    final repo = FakeDocumentRepository();
    await pumpCard(tester, repo);

    await tester.tap(find.byKey(const ValueKey('record_document_button')));
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byKey(const ValueKey('more_copies')));
      await tester.pumpAndSettle();
    }
    // Left outstanding, so the count shows on the card rather than in collapsed history.
    await tester.tap(find.byKey(const ValueKey('release_now_checkbox')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('save_request_button')));
    await tester.pumpAndSettle();

    expect(repo.calls.single, contains('x4'));
    expect(find.textContaining('× 4'), findsOneWidget);
  });

  testWidgets('copies cannot go below one', (tester) async {
    await pumpCard(tester, FakeDocumentRepository());
    await tester.tap(find.byKey(const ValueKey('record_document_button')));
    await tester.pumpAndSettle();

    final fewer = tester.widget<IconButton>(find.byKey(const ValueKey('fewer_copies')));
    expect(fewer.onPressed, isNull);
  });

  testWidgets('marking an outstanding request released records the note', (tester) async {
    final repo = FakeDocumentRepository();
    await pumpCard(tester, repo);
    await tester.tap(find.byKey(const ValueKey('record_document_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('release_now_checkbox')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('save_request_button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('release_document_r1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('release_note_field')), 'picked up by the mother');
    await tester.tap(find.byKey(const ValueKey('confirm_release_button')));
    await tester.pumpAndSettle();

    expect(repo.calls.last, 'release r1 picked up by the mother');
    expect(find.text('Documents: nothing outstanding'), findsOneWidget);
  });

  testWidgets('the release dialog says it cannot be undone', (tester) async {
    final repo = FakeDocumentRepository();
    await pumpCard(tester, repo);
    await tester.tap(find.byKey(const ValueKey('record_document_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('release_now_checkbox')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('save_request_button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('release_document_r1')));
    await tester.pumpAndSettle();

    expect(find.textContaining('cannot be undone'), findsOneWidget);
    expect(find.textContaining('new request'), findsOneWidget);
  });

  testWidgets('a refusal is shown and nothing is added', (tester) async {
    final repo = FakeDocumentRepository()..failWith = 'Student not found.';
    await pumpCard(tester, repo);

    await tester.tap(find.byKey(const ValueKey('record_document_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('save_request_button')));
    await tester.pumpAndSettle();

    expect(find.text('Student not found.'), findsOneWidget);
    expect(find.text('No documents requested yet'), findsOneWidget);
  });
}
