import 'loan_application_flow.dart';
import 'widgets/loan_progress_indicator.dart';
import 'package:flutter/material.dart';
import 'app_theme.dart';
import 'notification_bell_action.dart';
import 'email_otp_verification_screen.dart';
import 'models/loan_consent_submission.dart';
import 'models/loan_agreement_snapshot.dart';
import 'demo_loan_consent_screen.dart';
import 'co_maker_invitation_screen.dart';
import 'loan_calculator_service.dart';

class ReviewTermsScreen extends StatefulWidget {
  final LoanApplicationFlow flow;

  const ReviewTermsScreen({
    super.key,
    required this.flow,
    required this.snapshot,
  });

  final LoanAgreementSnapshot snapshot;

  @override
  State<ReviewTermsScreen> createState() => _ReviewTermsScreenState();
}

class _ReviewTermsScreenState extends State<ReviewTermsScreen> {
  bool _acceptedTerms = false;
  bool _acceptedPromissoryNote = false;
  bool _certifiedInformation = false;

  LoanConsentSubmission get _consent => LoanConsentSubmission(
    termsAccepted: _acceptedTerms,
    promissoryNoteAccepted: _acceptedPromissoryNote,
    promissoryNoteText: PromissoryNoteCard.textFor(widget.snapshot),
    informationCertified: _certifiedInformation,
    witnessNames: [widget.snapshot.witnessOne, widget.snapshot.witnessTwo],
    withCoMaker: widget.flow.requireCoMaker,
  );

  bool get _isValidated {
    final witnesses = _consent.normalizedWitnessNames;
    if (witnesses.length != 2) {
      return false;
    }
    try {
      _consent.validate();
      return true;
    } on StateError {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.flow.participantsDemo) {
      return DemoLoanConsentScreen(
        key: ValueKey(widget.snapshot),
        flow: widget.flow,
        snapshot: widget.snapshot,
      );
    }
    if (widget.flow.previewOnly) {
      return BorrowerAgreementPreviewScreen(
        flow: widget.flow,
        snapshot: widget.snapshot,
      );
    }
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: _buildAppBar(),
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.all(AppTheme.spacingL),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LoanProgressIndicator.forApplication(
                LoanApplicationStep.review,
                participantsDemo: false,
              ),
              const SizedBox(height: AppTheme.spacingL),
              TermsCard(withCoMaker: widget.flow.requireCoMaker),
              const SizedBox(height: AppTheme.spacingL),
              PromissoryNoteCard(snapshot: widget.snapshot),
              const SizedBox(height: AppTheme.spacingL),
              const Text(
                'Please review the Terms & Conditions carefully before proceeding.',
                style: TextStyle(
                  color: Color(0xFF7D8A82),
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: AppTheme.spacingM),
              AgreementCheckbox(
                label:
                    'I have read, understood, and agree to the Terms and Conditions.',
                value: _acceptedTerms,
                onChanged: (value) {
                  setState(() {
                    _acceptedTerms = value ?? false;
                  });
                },
              ),
              const SizedBox(height: AppTheme.spacingM),
              AgreementCheckbox(
                label:
                    'I have read, understood, and agree to the Promissory Note.',
                value: _acceptedPromissoryNote,
                onChanged: (value) {
                  setState(() {
                    _acceptedPromissoryNote = value ?? false;
                  });
                },
              ),
              const SizedBox(height: AppTheme.spacingM),
              AgreementCheckbox(
                label:
                    'I certify that all information provided in this loan application is true and correct.',
                value: _certifiedInformation,
                onChanged: (value) {
                  setState(() {
                    _certifiedInformation = value ?? false;
                  });
                },
              ),
              const SizedBox(height: AppTheme.spacingL),
              const Text(
                'Witness names',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: AppTheme.spacingS),
              const Text(
                'The witness names from Participants will be saved with your agreement.',
              ),
              const SizedBox(height: AppTheme.spacingM),
              Text('Witness 1: ${widget.snapshot.witnessOne}'),
              const SizedBox(height: AppTheme.spacingS),
              Text('Witness 2: ${widget.snapshot.witnessTwo}'),
              if (widget.snapshot.witnessOne.trim().isNotEmpty &&
                  widget.snapshot.witnessTwo.trim().isNotEmpty &&
                  widget.snapshot.witnessOne.trim().toLowerCase() ==
                      widget.snapshot.witnessTwo.trim().toLowerCase())
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Enter two different witnesses.',
                    style: TextStyle(color: Colors.red),
                  ),
                ),
              const SizedBox(height: AppTheme.spacingXL),
              PrimaryButton(
                isEnabled: _isValidated,
                label: 'Continue',
                onPressed: _isValidated
                    ? () {
                        widget.flow.draft.consent = _consent;
                        widget.flow.push(
                          context,
                          (_) => widget.flow.requireCoMaker
                              ? BorrowerCoMakerInvitationScreen(
                                  flow: widget.flow,
                                  snapshot: widget.snapshot,
                                )
                              : EmailOtpVerificationScreen(flow: widget.flow),
                        );
                      }
                    : null,
              ),
              const SizedBox(height: AppTheme.spacingXL),
            ],
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      actions: const [NotificationBellAction()],
      backgroundColor: AppTheme.cardWhite,
      elevation: 0,
      leading: IconButton(
        icon: const Icon(
          Icons.arrow_back_ios_new,
          color: AppTheme.mutedGray,
          size: 20,
        ),
        onPressed: () => Navigator.of(context).pop(),
      ),
      title: const Text(
        'Review',
        style: TextStyle(
          color: Color(0xFF183A24),
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
      centerTitle: true,
    );
  }
}

class TermsCard extends StatelessWidget {
  const TermsCard({super.key, this.withCoMaker = true});

  /// False for Regular Members, who do not have a co-maker.
  final bool withCoMaker;

  /// Terms and Conditions clauses, numbered when shown. Regular Members have no
  /// co-maker, so the co-maker obligations (4(d), 5, 6 and 7) are omitted or
  /// stated for the borrower alone. Associate Members see the full text.
  static List<String> clauses({required bool withCoMaker}) => withCoMaker
      ? const [
          'The loan shall be payable in __________ mo/s. with monthly amortization of PhP __________ thru salary deduction/ATM retention or issuance of PDC to commence on the payroll date immediately succeeding the date of loan granted.',
          'The borrower hereby agrees to pay the <b>2% interest per month</b>. The borrower also agrees that the above interest rate of the loan as well as all fees and charges under this agreement/note maybe increase by the coop anytime during the term of the loan if CSUCC ER MPC so requires. The borrower shall be notified of the increase which shall take effect on the next scheduled amortization.',
          'The borrower that in case of his transfer of assignment where he/she no longer receives his salary from his former station, the loan shall become <b>due and demandable</b>.',
          'In the event the borrower is TERMINATED/SEPARATED from CSU Cabadbaran City (CSUCC), (a) the borrower\'s outstanding loan shall become <b>Due and Demandable</b>; (b) the borrower hereby agrees that all his salaries, bonuses, separation/gratuity pay, retirement benefits, and all other benefits due to him from his/employer and from any other sources (SSS, GSIS, etc.) shall be withheld by his/her employer and remitted to the CSUCC ER MPC to settle the borrower\'s outstanding loan; (c) if the outstanding loan plus all interest thereon have been fully settled by the borrower (d) if the amount collected from the borrower is insufficient to cover the borrower\'s outstanding obligation with the coop, the Co-Maker agrees to settle the balance of the loan and authorizes the Head of Office/Disbursing Officer to withhold his/her Payroll until the loan balance has been settled:',
          'In the event the Co-maker is terminated/separated from service with CSU Cabadbaran City (CSUCC), the borrower shall submit to the Coop a qualified and acceptable replacement of the Co-maker for the loan as determined by the Coop within ten (10) days from termination/separation of the co-maker. Failure to do so shall constitute an event of Default hereunder.',
          'The Borrower and Co-maker shall be <b>jointly and severally liable</b> to the CSUCC ER MPC for the full payment and complete performance of such obligation from any one of them;',
          'The borrower and co-maker hereby assign in favor of CSUCC ER MPC their salaries, allowances, bonuses, retirement benefits, separation/gratuity pay, monetary value of their accumulated leave credits/service credits and other monies/benefits (collectively referred to as receivable) due to them from their employer, SSS, GSIS or from whatever source. The liability of the borrower and co-maker under this assignment shall extend to all renewals and/or extensions of time of payment of the loan plus all interest thereon. To affect above assignment, the borrower and co-maker irrevocably appoint and constitute CSUCC ER MPC as their True and Lawful Attorney-In-Fact with full power and authority to apply or use the proceeds of the Receivables in payment of the loan plus interest thereon, to collect the amounts due hereunder and endorsed any checks or other instruments and to file any claims on institute any proceedings which are necessary to protect the bank\'s right under the Assignment.',
          'The borrower agrees and authorizes CSUCC ER MPC to act as his agent to, (a) periodically deduct from his/her salary and other remuneration the amortization of the loan and (b) remit the same to CSUCC ER MPC not later than the 10th banking after each payroll date without demand, protest or notice of any kind;',
          'The borrower agrees that any legal action suit or proceedings arising out or relating to this agreement/note, or other documentation contemplated hereby maybe instituted by the CSUCC ER MPC and its option in the appropriate Courts of Agusan del Norte or in any other jurisdiction where the assets or properties of the borrowers, maybe found. The borrower hereby irrevocably submits himself to the jurisdiction of such courts;',
          'The borrower shall pay the CSUCC ER MPC reasonable attorney\'s fees which shall be in the amount equal to <b>twenty (20%) percent</b> of the total amount due, regardless of whether or not CSUCC ER MPC institutes suit for purposes of collection and any and all cost of litigation the event CSUCC ER MPC is constrained to institute a court suit to enforce collection of amounts due hereunder or for breach of any terms of this agreement/note;',
          'The borrower agrees to pay a service fee of <b>One percent (1%)</b> of the loaned amount.',
          'Violation from the Terms and Conditions shall make the Loan <b>DUE and DEMANDABLE</b>.',
        ]
      : const [
          'The loan shall be payable in __________ mo/s. with monthly amortization of PhP __________ thru salary deduction/ATM retention or issuance of PDC to commence on the payroll date immediately succeeding the date of loan granted.',
          'The borrower hereby agrees to pay the <b>2% interest per month</b>. The borrower also agrees that the above interest rate of the loan as well as all fees and charges under this agreement/note maybe increase by the coop anytime during the term of the loan if CSUCC ER MPC so requires. The borrower shall be notified of the increase which shall take effect on the next scheduled amortization.',
          'The borrower that in case of his transfer of assignment where he/she no longer receives his salary from his former station, the loan shall become <b>due and demandable</b>.',
          'In the event the borrower is TERMINATED/SEPARATED from CSU Cabadbaran City (CSUCC), (a) the borrower\'s outstanding loan shall become <b>Due and Demandable</b>; (b) the borrower hereby agrees that all his salaries, bonuses, separation/gratuity pay, retirement benefits, and all other benefits due to him from his/employer and from any other sources (SSS, GSIS, etc.) shall be withheld by his/her employer and remitted to the CSUCC ER MPC to settle the borrower\'s outstanding loan; (c) if the outstanding loan plus all interest thereon have been fully settled by the borrower.',
          'The Borrower shall be <b>liable</b> to the CSUCC ER MPC for the full payment and complete performance of such obligation;',
          'The borrower hereby assigns in favor of CSUCC ER MPC his/her salaries, allowances, bonuses, retirement benefits, separation/gratuity pay, monetary value of his/her accumulated leave credits/service credits and other monies/benefits (collectively referred to as receivable) due to him/her from his/her employer, SSS, GSIS or from whatever source. The liability of the borrower under this assignment shall extend to all renewals and/or extensions of time of payment of the loan plus all interest thereon. To affect above assignment, the borrower irrevocably appoints and constitutes CSUCC ER MPC as his/her True and Lawful Attorney-In-Fact with full power and authority to apply or use the proceeds of the Receivables in payment of the loan plus interest thereon, to collect the amounts due hereunder and endorsed any checks or other instruments and to file any claims on institute any proceedings which are necessary to protect the bank\'s right under the Assignment.',
          'The borrower agrees and authorizes CSUCC ER MPC to act as his agent to, (a) periodically deduct from his/her salary and other remuneration the amortization of the loan and (b) remit the same to CSUCC ER MPC not later than the 10th banking after each payroll date without demand, protest or notice of any kind;',
          'The borrower agrees that any legal action suit or proceedings arising out or relating to this agreement/note, or other documentation contemplated hereby maybe instituted by the CSUCC ER MPC and its option in the appropriate Courts of Agusan del Norte or in any other jurisdiction where the assets or properties of the borrowers, maybe found. The borrower hereby irrevocably submits himself to the jurisdiction of such courts;',
          'The borrower shall pay the CSUCC ER MPC reasonable attorney\'s fees which shall be in the amount equal to <b>twenty (20%) percent</b> of the total amount due, regardless of whether or not CSUCC ER MPC institutes suit for purposes of collection and any and all cost of litigation the event CSUCC ER MPC is constrained to institute a court suit to enforce collection of amounts due hereunder or for breach of any terms of this agreement/note;',
          'The borrower agrees to pay a service fee of <b>One percent (1%)</b> of the loaned amount.',
          'Violation from the Terms and Conditions shall make the Loan <b>DUE and DEMANDABLE</b>.',
        ];

  @override
  Widget build(BuildContext context) {
    final clauses = TermsCard.clauses(withCoMaker: withCoMaker);
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppTheme.cardWhite,
        borderRadius: BorderRadius.circular(AppTheme.cardBorderRadius),
        boxShadow: AppTheme.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Column(
              children: [
                Image.asset('assets/csucc-logo.png', width: 72, height: 72),
                const SizedBox(height: AppTheme.spacingS),
                const Text(
                  'CSUCC EMPLOYEES AND RETIREES',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Color(0xFF183A24),
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Text(
                  'MULTI-PURPOSE COOPERATIVE (CSUCC ER MPC)',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Color(0xFF183A24),
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Text(
                  'City of Cabadbaran',
                  style: TextStyle(color: Color(0xFF4A5568), fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTheme.spacingL),
          const Text(
            'TERMS AND CONDITIONS',
            style: TextStyle(
              color: Color(0xFF183A24),
              fontSize: 14,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.0,
            ),
          ),
          const SizedBox(height: 16),
          for (var i = 0; i < clauses.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            Text(
              '${i + 1}. ${clauses[i]}',
              style: const TextStyle(
                color: Color(0xFF4A5568),
                fontSize: 13,
                fontWeight: FontWeight.w400,
                height: 1.5,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class PromissoryNoteCard extends StatelessWidget {
  const PromissoryNoteCard({super.key, required this.snapshot});

  final LoanAgreementSnapshot snapshot;

  static String textFor(LoanAgreementSnapshot snapshot) =>
      'I promise to pay to the order of CSUCC Employees and Retirees '
      'Multi-Purpose Cooperative (CSUCC ER MPC) the amount of '
      '${LoanCalculatorService.formatCurrency(snapshot.amount)}, plus '
      'monthly interest of '
      '${LoanCalculatorService.formatPercentage(snapshot.computation.interestRate, compact: true)}.\n\n'
      'I authorize the Cashier of Caraga State University Cabadbaran City '
      '(CSUCC) to deduct the loan installment from my salary. I further '
      'agree to pay monthly amortization through postdated checks (PDC) '
      'when required, based on my capacity to pay and not from my net '
      'take-home pay.';

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: AppTheme.cardWhite,
      borderRadius: BorderRadius.circular(AppTheme.cardBorderRadius),
      boxShadow: AppTheme.cardShadow,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'PROMISSORY NOTE',
          style: TextStyle(
            color: Color(0xFF183A24),
            fontSize: 14,
            fontWeight: FontWeight.w700,
            letterSpacing: 1,
          ),
        ),
        const SizedBox(height: AppTheme.spacingM),
        Text(
          textFor(snapshot),
          style: TextStyle(color: Color(0xFF4A5568), fontSize: 13, height: 1.5),
        ),
      ],
    ),
  );
}

class AgreementCheckbox extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool?> onChanged;

  const AgreementCheckbox({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppTheme.spacingL),
      decoration: BoxDecoration(
        color: AppTheme.cardWhite,
        borderRadius: BorderRadius.circular(16),
        boxShadow: AppTheme.cardShadow,
      ),
      child: Row(
        children: [
          Checkbox(
            value: value,
            onChanged: onChanged,
            activeColor: AppTheme.primaryGreen,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(width: AppTheme.spacingM),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: Color(0xFF183A24),
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class PrimaryButton extends StatelessWidget {
  final bool isEnabled;
  final String label;
  final VoidCallback? onPressed;

  const PrimaryButton({
    super.key,
    required this.isEnabled,
    required this.label,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: isEnabled
              ? AppTheme.primaryGreen
              : const Color(0xFFB8C4B8),
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}
