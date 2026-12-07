import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:coop_frontend/models/loan_consent_submission.dart';
import 'package:coop_frontend/review_terms_screen.dart';

/// The numbered terms exactly as the member reads them, without formatting.
String shownTerms({required bool withCoMaker}) {
  final clauses = TermsCard.clauses(withCoMaker: withCoMaker);
  return [
    for (var i = 0; i < clauses.length; i++)
      '${i + 1}. ${clauses[i].replaceAll(RegExp(r'</?b>'), '')}',
  ].join('\n\n');
}

String savedTerms(String sql, String tag) =>
    RegExp('\\\$$tag\\\$(.*?)\\\$$tag\\\$', dotAll: true)
        .firstMatch(sql)!
        .group(1)!;

void main() {
  test('the saved full terms match the Associate Member review text', () {
    final sql = File(
      'supabase/migrations/20261112030000_loan_submission_agreements.sql',
    ).readAsStringSync();
    expect(TermsCard.clauses(withCoMaker: true), hasLength(12));
    expect(savedTerms(sql, 'terms'), shownTerms(withCoMaker: true));
    expect(sql, contains(LoanConsentSubmission.termsVersion));
  });

  test('the saved Regular Member terms match their review text', () {
    final sql = File(
      'supabase/migrations/20261207160000_regular_member_loan_terms.sql',
    ).readAsStringSync();
    expect(savedTerms(sql, 'regular_terms'), shownTerms(withCoMaker: false));
    expect(savedTerms(sql, 'terms'), shownTerms(withCoMaker: true));
    expect(sql, contains(LoanConsentSubmission.regularTermsVersion));
    expect(sql, contains(LoanConsentSubmission.termsVersion));
  });

  test('each member type submits the version of the terms they read', () {
    LoanConsentSubmission consent({required bool withCoMaker}) =>
        LoanConsentSubmission(
          termsAccepted: true,
          promissoryNoteAccepted: true,
          promissoryNoteText: 'I promise to pay the cooperative.',
          informationCertified: true,
          withCoMaker: withCoMaker,
        );
    expect(
      consent(withCoMaker: true).acceptedTermsVersion,
      LoanConsentSubmission.termsVersion,
    );
    expect(
      consent(withCoMaker: false).acceptedTermsVersion,
      LoanConsentSubmission.regularTermsVersion,
    );
  });
}
