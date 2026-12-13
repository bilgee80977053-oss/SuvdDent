# Enterprise practice management: expansion register

**Draft 2026-12-13 · Audited reference: PR #63, commit `63f8469` · Production NO-GO.**
The [Enterprise Quality baseline](ENTERPRISE_QUALITY.md) remains mandatory.
Preview, old Live, main, academic Windows and production DB are not targets.
This is a bounded source/evidence inventory, not deployed capability or clinic acceptance.
**Partial** means relevant checked-in groundwork; **unverified** means no matching
implementation evidence located in this review, not a proof of absence.

## Order and non-duplication inventory

Numbers correspond to the requested modules. D = dependency. Listed acceptance
conditions are engineering entry/exit proposals; clinic policy is not implied.

| # / wave | Module and reusable evidence | Acceptance slice, dependency and principal risk |
|---|---|---|
| 2 / A | **Clinic & Staff Management — partial:** staff invitations, doctor profiles/working hours and catalog administration (Director staff/doctors/services controllers; `StaffInvitationTests`). | Scope staff actions to the clinic; test allowlisted responses and revoked access, then privileged MFA and invite-to-deactivate lifecycle. D: identity audit. Receptionist permissions need clinic approval; do not repurpose Nurse. |
| 15 / A | **Multi-Clinic Management — partial:** Clinic/Platform JWT separation, clinic-scoped persistence and PostgreSQL tenant tests. | Membership grants and clinic selection honor explicit assignments; no clinical data across clinics or implicit Platform read. D: #2 and data/role inventory. Shared-patient and organizational hierarchy rules require confirmation. |
| 9 / B | **Smart Appointment Scheduling — partial:** service/doctor discovery, availability, booking, cancel, atomic reschedule and idempotency. | Reuse constraints; test competing requests, retries, timezone/availability, failure rollback and reschedule invariants. D: #2, #15; needs policy on chairs, buffers, emergency and overbooking. |
| 1 / B | **Advanced Patient Portal — partial:** own-profile endpoint, Flutter patient booking/history, preferences. | Own-account only; show clear appointment status/recovery and accessible self-service. D: #9 and #17; delegated/minor access and clinical release need approval. |
| 16 / B | **Advanced Notifications — partial:** notification queue, preferences, appointment email/lifecycle and patient feed. | Synthetic outbox retries deduplicate and respect preferences; commit before dispatch; no PHI in templates or telemetry. D: #9; confirm approved channels, recipients and delivery operations separately. |
| 10 / B | **Waiting List — unverified:** reuse availability and outbox, not a second booking engine. | Join/withdraw/offer/release is idempotent; concurrent claims yield one booking, expired offers cannot book. D: #9 and #16. Clinic must approve ordering, expiry and contact rules. |
| 3 / C | **Electronic Dental Health Records — partial:** encounter access, note/draft/sign/addendum and performed procedure groundwork. Some endpoints are testing-only. | Clinical records remain tenant-scoped; signed records immutable; reasoned amendments audit actor/time/reason atomically; verify retention and read/access policies. D: #2, #15; requires clinical/legal review. |
| 4 / C | **Digital Odontogram — partial:** tooth identifiers, structured procedure and target models; no accepted full graphical chart observed. | Chart uses clinically approved tooth/surface vocabulary, distinguishes historical/current findings, supports keyboard/touch and append-only corrections. D: #3 and #17; clinician validates normal, mixed and atypical cases. |
| 5 / C | **Patient Medical Timeline — partial:** patient-period history service and gated acceptance endpoints. | Stable pagination, time order and provenance across notes/procedures, correctly authorized per event and no accidental display of unreleased notes. D: #3; confirm patient-view policy. |
| 6 / C | **Treatment Planning — partial:** encounter and structured treatment groundwork; not approved plan lifecycle. | Draft/review/accept/revise and trace interventions to an approved plan version; no auto-finalization. D: #3, #4; clinical sequencing, sign-off and status rules unapproved. |
| 7 / C | **Clinical Documents — unverified:** do not treat existing note text as file storage. | Tenant/record-bound access; validate file type/size, quarantine and scan synthetic uploads, retention/legal hold, restore metadata and content. D: #3; storage/provider and data residency decisions require approval. |
| 8 / C | **Digital Consent — unverified:** keep separate from login consent or OTP. | Trace presented template/version, signer and revocation history; no automatic medical consent. D: #3 and #7; qualified review of assent, representatives and signature validity. |
| 11 / D | **Billing & Invoicing — partial:** payment estimates, integer invoice math, review snapshot and synthetic Flutter projection. | Approved tariff snapshots and authoritative amount/currency; atomic ledger; estimate/draft must never appear issued or paid. D: #2 and #15; clinic/accounting validates tariffs, taxes and numbering. |
| 12 / D | **Payments & Refunds — partial:** synthetic duplicate claim and ledger rollback evidence, no established real settlement. | Synthetic provider verified/reconciled once per reference; partial and duplicate refund, ambiguous commit and over-refund tests. D: #11; real provider, money movement and fiscal receipt rules require approval. |
| 13 / D | **Inventory — unverified:** service catalog is not inventory. | Immutable stock movements, lot/expiry validation, one debit on concurrent consumption, corrections reconcile without silently changing clinical records. D: #2/#15; confirm consumption, valuation and waste policies. |
| 14 / E | **Business Intelligence — unverified:** no evidence of approved operational reporting. | Reconcile tenant-scoped aggregates against source facts; minimum necessary access, export audit, time-zone consistency and reproducible metric definitions. D: #9, #11, #13 as applicable. |
| 17 / A+ | **Multilingual Support — partial:** many Mongolian strings and styles; no verified full locale governance/resource coverage. | Resource-backed messaging, locale fallback and dates/currency, accessible typography, Mongolian clinical review, native and Web compatibility. Begin shared system in A; test every slice. |
| 18 / F | **Human-supervised AI Assistance — unverified, gated.** | Start only after clinical/data governance and explicit review; synthetic or approved de-identified evaluation, clinician review of all suggestions, provenance and an off switch. No diagnosis, treatment decisions, auto-orders, unsupervised record writes or external PHI. D: #3, #8 and independent governance. |

Dependency order: A (identity, roles, clinic scope, shared accessibility) →
B (scheduling/patient/outbox, then waiting list) → C (clinical records before
odontogram/timeline/plans/documents/consent) → D (financial integrity, inventory)
→ E (BI) → F (AI). Independent approved slices may proceed in parallel after
their prerequisites. Clinical data controls, ledger correctness and tenant
boundaries outrank feature count. Keep the modular monolith unless evidence
justifies a separate boundary.

## Definition of ready and done for every module

**Ready for implementation:** exact-SHA code/test inventory and reuse decision;
business requirements, owner decisions and non-goals; user stories and measurable
acceptance criteria; data ownership, migrations, retention/recovery and rollback;
versioned API/schema/errors/idempotency; role/permission matrix; UI/workflow
states and accessibility; threat model, abuse/failure and privacy review;
proposed automated/unit, integration, regression and affected E2E evidence.
Unapproved policy is listed separately, never invented. The module dossier and
technical documentation evolve with its small feature PRs.

**Done only with evidence:** passing exact-SHA pipeline and claimed test levels,
requirement-to-test links, measured outcomes, independently reviewed access,
data-concurrency/audit/recovery where relevant, security review, and compatible
client behavior. Required manual reviews and tests may not be silently skipped.
For applied controls follow [the Enterprise Quality release gates](ENTERPRISE_QUALITY.md).
Show each user role only its authorized tasks; design responsive, readable
light/dark states, recovery for loading/empty/error, keyboard and screen-reader
navigation, reduced-motion support, Mongolian language review, Android/iOS/Web
compatibility, and visible non-destructive confirmation. No design rewrite
or changes to the frozen releases in this milestone.

## First dossier: #2 Clinic & Staff, directory regression (ED-02A)

- **Business requirement and user story:** An active authorized Director in an
  assigned clinic can review doctor accounts (including inactive entries) to
  manage staffing; other roles must not gain the administrative directory.
  This locks an existing contract, not a new roles feature.
- **Data and API contract:** Reuse `Users.ClinicId` and current account fields;
  no migration or new table. `GET /api/admin/staff/doctors` uses the clinic
  authenticated by the API, never a client-supplied scope. 200 returns the
  six approved directory fields `userId/fullName/email/role/isActive/isEmailVerified`;
  401 for unauthenticated, 403 for authenticated without Director role.
  No patient or authentication fields are needed. No writes or messaging.
- **Permission and UI flows:** Director → own-clinic directory; Nurse, Patient,
  Doctor, Accountant and unauthenticated are not granted this administrative
  view by current Director-only policy. No new reception or cross-clinic
  permission. Future UI: loading, empty/active/inactive lists, retry, keyboard
  focus/error announcement, explicit clinic context; unchanged in ED-02A.
- **Threat model:** cross-clinic disclosure, overbroad staff response,
  cancelled/revoked assignment, accidental invitation side effect. Trust boundary
  is JWT plus server-side authorization/tenant scope; do not log directory
  payloads. Privileged MFA, revocation rules and audit/retention are separate
  foundation gates, not proven by this test.
- **Acceptance and regression:** two Directors see only expected Doctor IDs in
  their respective synthetic clinics; exact projected field allowlist; unauthenticated
  and Nurse responses denied; zero invitation sends. Implemented in
  `backend/DentalApi.IntegrationTests/StaffInvitationTests.cs`; in-memory
  SQLite, no live traffic or credentials. Existing invitation/replay and Flutter
  flows retained. PostgreSQL/physical devices/clinic UAT not claimed.
- **Next slice:** finish API/PHI data-flow and role inventory for Directory →
  Invitation → Activation → Revocation, confirm the clinic role/action taxonomy,
  then design MFA and a synthetic revoked-session test. No permission broadening
  by assumption.

### Readiness and reporting

This PR adds evidence to one authorization boundary but does not close any
production gate or change the previous weighted production score. Do not use
18-module completion as an unweighted percent. At 09:00, 15:00 and 21:00 Ulaanbaatar,
report module IDs/status, exact-commit verification, still-open owner/clinic
decisions, security and quality/debt, and measured versus unmeasured production
gates. Recalculate a score only with an evidence-by-criterion reassessment and
explicit scope; the historical production/functional baseline remains dated.
