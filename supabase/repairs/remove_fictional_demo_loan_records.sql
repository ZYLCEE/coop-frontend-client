-- Remove only loan applications whose application code uses the dedicated
-- LA-DEMO-2026-#### demo prefix. Member profile rows are preserved.
-- Run the complete script in the Supabase SQL Editor.
--
-- The application code is the stable identifier used by the demo records.
-- Do not broaden this filter to ordinary LA-2026-* loan application codes.

BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '30s';
SELECT pg_advisory_xact_lock(hashtext('csucc-fictional-demo-2026-v1'));

CREATE TEMP TABLE csucc_demo_loan_targets ON COMMIT DROP AS
SELECT loan.id AS loan_uuid, loan.application_id AS application_code
FROM public.loan_applications AS loan
WHERE loan.application_id ~ '^LA-DEMO-2026-[0-9]{4}$';

DO $$
DECLARE
  target_count integer;
  unexpected_fk text;
BEGIN
  SELECT count(*) INTO target_count FROM csucc_demo_loan_targets;
  IF target_count = 0 THEN
    RAISE EXCEPTION 'No loan records with application codes LA-DEMO-2026-#### were found; nothing was deleted.';
  END IF;

  -- If the hosted schema has acquired another direct FK, stop instead of
  -- risking a partial cleanup or guessing how that table should be handled.
  SELECT string_agg(format('%I.%I', child_ns.nspname, child.relname), ', ')
    INTO unexpected_fk
  FROM pg_constraint AS fk
  JOIN pg_class AS child ON child.oid = fk.conrelid
  JOIN pg_namespace AS child_ns ON child_ns.oid = child.relnamespace
  WHERE fk.contype = 'f'
    AND fk.confrelid = 'public.loan_applications'::regclass
    AND child_ns.nspname = 'public'
    AND child.relname NOT IN (
      'loan_payments', 'loan_documents', 'application_verifications',
      'application_consent_evidence', 'application_workflow_events',
      'application_review_cycles', 'committee_review_events',
      'application_final_decisions', 'loan_submission_agreements',
      'portal_action_requests', 'portal_rejection_requests',
      'application_email_outbox'
    );
  IF unexpected_fk IS NOT NULL THEN
    RAISE EXCEPTION 'Cleanup stopped: unreviewed loan-application references exist in %. No rows were deleted.', unexpected_fk;
  END IF;

  -- The final-decision table is intentionally immutable. A demo loan with a
  -- final decision needs an explicit audited repair rather than bypassing it.
  IF to_regclass('public.application_final_decisions') IS NOT NULL
     AND EXISTS (
       SELECT 1 FROM public.application_final_decisions AS decision
       JOIN csucc_demo_loan_targets AS target
         ON target.loan_uuid = decision.application_id
     ) THEN
    RAISE EXCEPTION 'Cleanup stopped: at least one demo loan has an immutable final decision. No rows were deleted.';
  END IF;
END $$;

-- Remove workflow children first. These are scoped by the exact seeded loan IDs.
DO $$
BEGIN
  IF to_regclass('public.individual_review_decisions') IS NOT NULL
     AND to_regclass('public.review_assignments') IS NOT NULL
     AND to_regclass('public.application_review_cycles') IS NOT NULL THEN
    DELETE FROM public.individual_review_decisions AS decision
    USING public.review_assignments AS assignment,
          public.application_review_cycles AS cycle,
          csucc_demo_loan_targets AS target
    WHERE decision.assignment_id = assignment.id
      AND assignment.review_cycle_id = cycle.id
      AND cycle.application_id = target.loan_uuid;
  END IF;

  IF to_regclass('public.committee_notification_links') IS NOT NULL
     AND to_regclass('public.review_assignments') IS NOT NULL
     AND to_regclass('public.application_review_cycles') IS NOT NULL THEN
    DELETE FROM public.committee_notification_links AS link
    USING public.review_assignments AS assignment,
          public.application_review_cycles AS cycle,
          csucc_demo_loan_targets AS target
    WHERE link.assignment_id = assignment.id
      AND assignment.review_cycle_id = cycle.id
      AND cycle.application_id = target.loan_uuid;
  END IF;

  IF to_regclass('public.committee_review_events') IS NOT NULL THEN
    DELETE FROM public.committee_review_events AS event
    USING csucc_demo_loan_targets AS target
    WHERE event.application_id = target.loan_uuid;
  END IF;

  IF to_regclass('public.review_assignments') IS NOT NULL
     AND to_regclass('public.application_review_cycles') IS NOT NULL THEN
    DELETE FROM public.review_assignments AS assignment
    USING public.application_review_cycles AS cycle,
          csucc_demo_loan_targets AS target
    WHERE assignment.review_cycle_id = cycle.id
      AND cycle.application_id = target.loan_uuid;
  END IF;

  IF to_regclass('public.application_review_cycles') IS NOT NULL THEN
    DELETE FROM public.application_review_cycles AS cycle
    USING csucc_demo_loan_targets AS target
    WHERE cycle.application_id = target.loan_uuid;
  END IF;

  IF to_regclass('public.application_verifications') IS NOT NULL THEN
    DELETE FROM public.application_verifications AS verification
    USING csucc_demo_loan_targets AS target
    WHERE verification.application_id = target.loan_uuid;
  END IF;

  IF to_regclass('public.application_consent_evidence') IS NOT NULL THEN
    DELETE FROM public.application_consent_evidence AS evidence
    USING csucc_demo_loan_targets AS target
    WHERE evidence.application_id = target.loan_uuid;
  END IF;

  IF to_regclass('public.application_workflow_events') IS NOT NULL THEN
    DELETE FROM public.application_workflow_events AS event
    USING csucc_demo_loan_targets AS target
    WHERE event.application_id = target.loan_uuid;
  END IF;

  IF to_regclass('public.loan_submission_agreements') IS NOT NULL THEN
    DELETE FROM public.loan_submission_agreements AS agreement
    USING csucc_demo_loan_targets AS target
    WHERE agreement.application_id = target.loan_uuid;
  END IF;

  IF to_regclass('public.portal_action_requests') IS NOT NULL THEN
    DELETE FROM public.portal_action_requests AS request
    USING csucc_demo_loan_targets AS target
    WHERE request.application_id = target.loan_uuid;
  END IF;

  IF to_regclass('public.portal_rejection_requests') IS NOT NULL THEN
    DELETE FROM public.portal_rejection_requests AS request
    USING csucc_demo_loan_targets AS target
    WHERE request.application_id = target.loan_uuid;
  END IF;

  IF to_regclass('public.application_email_outbox') IS NOT NULL THEN
    DELETE FROM public.application_email_outbox AS email
    USING csucc_demo_loan_targets AS target
    WHERE email.application_id = target.loan_uuid;
  END IF;

  -- Deleting documents cascades their version/review rows by the schema's
  -- declared document foreign keys. Payments also cascade from the loan row.
  IF to_regclass('public.loan_documents') IS NOT NULL THEN
    DELETE FROM public.loan_documents AS document
    USING csucc_demo_loan_targets AS target
    WHERE document.loan_application_id = target.loan_uuid;
  END IF;

  DELETE FROM public.loan_applications AS loan
  USING csucc_demo_loan_targets AS target
  WHERE loan.id = target.loan_uuid;
END $$;

-- Report removed loan records and confirm the member demo profiles remain.
SELECT
  (SELECT count(*) FROM csucc_demo_loan_targets) AS demo_loans_removed,
  (SELECT count(*) FROM public.members
   WHERE member_id LIKE 'DEMO-2026-%') AS demo_member_profiles_preserved,
  (SELECT count(*) FROM public.loan_applications
   WHERE application_id LIKE 'LA-DEMO-2026-%') AS remaining_demo_loan_codes;

COMMIT;
