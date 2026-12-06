import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:coop_frontend/documents_disbursement_screen.dart';
import 'package:coop_frontend/loan_calculator_service.dart';
import 'package:coop_frontend/models/loan_document.dart';
import 'package:coop_frontend/services/document_check_service.dart';
import 'package:coop_frontend/services/document_picker_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
// ignore: depend_on_referenced_packages
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Picker extends DocumentPickerService {
  @override
  Future<SelectedLoanDocument?> recoverLostSelection() async => null;
  @override
  Future<SelectedLoanDocument?> pick(
    LoanDocumentKind kind,
    DocumentSource source,
  ) async => SelectedLoanDocument.fromBytes(
    kind: kind,
    name: '${kind.name}.pdf',
    bytes: Uint8List.fromList(utf8.encode('%PDF-1.4\n%%EOF')),
  );
}

/// Answers each check from [answers]; a kind mapped to a Completer waits.
class _Checker extends DocumentCheckService {
  _Checker(this.answers) : super(baseUrl: 'http://unused');
  final Map<LoanDocumentKind, Object> answers;
  final checked = <LoanDocumentKind>[];

  @override
  Future<DocumentCheckResult> check(
    SelectedLoanDocument document, {
    LoanDocumentKind? kind,
  }) async {
    final requirement = kind ?? document.kind;
    checked.add(requirement);
    final answer = answers[requirement];
    final result = answer is Completer<DocumentCheckResult>
        ? await answer.future
        : answer as DocumentCheckResult;
    return documentCheckResults[document] = result;
  }
}

const _ok = DocumentCheckResult(DocumentCheckStatus.verified);

void main() {
  // The notification bell in the app bar needs a Supabase instance.
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.test',
      publishableKey: 'test-key',
      authOptions: const FlutterAuthClientOptions(
        localStorage: EmptyLocalStorage(),
        detectSessionInUri: false,
        autoRefreshToken: false,
      ),
      httpClient: MockClient((_) async => http.Response('[]', 200)),
    );
  });

  Future<void> open(WidgetTester tester, _Checker checker) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: DocumentsDisbursementScreen(
          loanAmount: 50000,
          loanType: LoanType.regular,
          tenure: 12,
          computation: LoanCalculatorService().calculate(
            principal: 50000,
            months: 12,
            loanType: LoanType.regular,
          ),
          picker: _Picker(),
          checker: checker,
          onReview: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> select(WidgetTester tester, String title) async {
    await tester.ensureVisible(find.text(title));
    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();
  }

  bool canContinue(WidgetTester tester) =>
      tester
          .widget<ElevatedButton>(
            find.widgetWithText(ElevatedButton, 'Continue'),
          )
          .onPressed !=
      null;

  testWidgets('A rejected document blocks Continue until it is replaced', (
    tester,
  ) async {
    final checker = _Checker({
      LoanDocumentKind.payslip: const DocumentCheckResult(
        DocumentCheckStatus.rejected,
        message: 'This file looks like a Valid ID, not a Pay Slip.',
      ),
      LoanDocumentKind.validId: _ok,
      LoanDocumentKind.employerCertification: _ok,
    });
    await open(tester, checker);
    await select(tester, 'Pay Slip *');
    await select(tester, 'Valid Identification *');
    await select(tester, 'Employer Certification *');

    expect(
      find.textContaining('This file looks like a Valid ID, not a Pay Slip.'),
      findsOneWidget,
    );
    expect(find.textContaining('Waiting on: Pay Slip'), findsOneWidget);
    expect(canContinue(tester), isFalse);

    checker.answers[LoanDocumentKind.payslip] = _ok;
    await select(tester, 'Pay Slip *');
    expect(
      find.text('Document recognized · Tap card to replace'),
      findsNWidgets(3),
    );
    expect(canContinue(tester), isTrue);
  });

  testWidgets('Continue waits while a document is being checked', (
    tester,
  ) async {
    final pending = Completer<DocumentCheckResult>();
    final checker = _Checker({
      LoanDocumentKind.payslip: _ok,
      LoanDocumentKind.validId: pending,
      LoanDocumentKind.employerCertification: _ok,
    });
    await open(tester, checker);
    await select(tester, 'Pay Slip *');
    await select(tester, 'Employer Certification *');
    // The ID check stays pending; its spinner keeps animating.
    await tester.ensureVisible(find.text('Valid Identification *'));
    await tester.tap(find.text('Valid Identification *'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Files'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Checking document…'), findsOneWidget);
    expect(canContinue(tester), isFalse);

    pending.complete(_ok);
    await tester.pumpAndSettle();
    expect(canContinue(tester), isTrue);
  });

  testWidgets('An unreachable checker blocks Continue and offers Retry', (
    tester,
  ) async {
    final checker = _Checker({
      LoanDocumentKind.payslip: const DocumentCheckResult(
        DocumentCheckStatus.unavailable,
        message: 'The document checker could not be reached.',
      ),
      LoanDocumentKind.validId: _ok,
      LoanDocumentKind.employerCertification: _ok,
    });
    await open(tester, checker);
    await select(tester, 'Pay Slip *');
    await select(tester, 'Valid Identification *');
    await select(tester, 'Employer Certification *');
    expect(canContinue(tester), isFalse);

    checker.answers[LoanDocumentKind.payslip] = _ok;
    await tester.ensureVisible(find.text('Retry'));
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(canContinue(tester), isTrue);
  });

  testWidgets('Optional supporting documents are not checked', (tester) async {
    final checker = _Checker({});
    await open(tester, checker);
    await select(tester, 'Other Supporting Documents');
    expect(checker.checked, isEmpty);
  });
}
