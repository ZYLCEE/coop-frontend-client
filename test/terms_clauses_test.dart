import 'package:coop_frontend/review_terms_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Associate Members see all 12 clauses, including co-maker terms', () {
    final clauses = TermsCard.clauses(withCoMaker: true);
    expect(clauses, hasLength(12));
    expect(clauses[4], startsWith('In the event the Co-maker is terminated'));
    expect(clauses[5], contains('jointly and severally liable'));
  });

  test('Regular Members see the terms without any co-maker wording', () {
    final clauses = TermsCard.clauses(withCoMaker: false);
    expect(clauses, hasLength(11));
    for (final clause in clauses) {
      expect(clause.toLowerCase(), isNot(contains('co-maker')));
    }
    expect(clauses[3], endsWith('fully settled by the borrower.'));
    expect(clauses.last, contains('DUE and DEMANDABLE'));
  });
}
