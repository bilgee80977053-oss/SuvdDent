# Autonomous development handover

## Current #139 verified handoff (2026-12-26, 20:47 UB)

Latest verified draft [#139](https://github.com/bilgee80977053-oss/SuvdDent/pull/139) product
`a2494fe0426f67e30e3536ba51889589590b1e56` / review head
`718c66d4af374a0540acf9853dcee6c98f8f5bc3`.
[Exact CI](https://github.com/bilgee80977053-oss/SuvdDent/actions/runs/51949235577/job/160617172618)
backend 796/0/6, Flutter 327/0/0, analyzer clean, synthetic Director HTTP 1/1,
functional and Doctor Web compile PASS. See DEVELOPMENT_CHECKPOINT.md for
initial failed test and focused diagnostic; fixed uncaught immediate 503
with the same test and no gate weakening. No actual SMS, financial or database
workflow, hosting/deployment, actual-device acceptance or main merge.

Preserved WIP auth cache/notice refresh `53bbabc5c36b132b671781052f06fbfa25f72544`
on pre-fix #139 review branch, and Director assignment conflict recovery
`6102bfa17b0a9bd55b64c764c605d12d07a4a5fb` on the separate #138 base; neither
has integrated runtime acceptance. When authorized Cloud capacity returns,
rebase/squash these scoped patches on latest corrected #139 review head,
verify exact patch parity and run full offline backend/Flutter/target cases,
fresh advisory scan, synthetic loopback/two Web; avoid duplicate PRs.
Respect pending operator approvals for new disposable PostgreSQL 18 and
authenticated browser test. Doctor daily booked-time metadata read requires
narrow role/business permission; no patient identity/clinical access or gate
expansion. No pending clinical-preferences PR approval workaround.

Cloud usage limited again at 20:32 UB; no continuous execution claim. Phase A
25/100, production NO-GO; exact candidate data/recovery, real browser/device,
role/data-flow, security/performance, clinical/legal/user acceptance remain
open. This documentation-only branch records the tested product as source.

## #137 verified, #138 and reminder/estimate follow-up pending

[Run 51945965423, job 160606890091](https://github.com/bilgee80977053-oss/SuvdDent/actions/runs/51945965423/job/160606890091)
verified product `331dac632e7b6c3e6d3907e6e7c61ee3712f381c` at review head
`d5cedbfef0979e265e64246ec5c6355644ebf79a`. Backend passed 792, failed 0,
skipped 6. Flutter analysis was clean, widgets passed 325 with zero failures
or skips, synthetic client loopback passed 1/1 and functional and Doctor Web compiled.

At preparation, #138 scheduling inputs and profile recovery await CI. The
successor also needs verification of the reminder cutoff after lock waits
and explicit non-final estimate refresh. No real delivery or payment evidence.

## #135 and #136 verified, profile and service review pending

Verified #135 Doctor self-service and invitation status at product
`537219308db875ebdf5d8208ded509d9b12babbc`, head `74094e9c35e7135c6d309bc558c745d44ddae342`.
[Hosted #136](https://github.com/bilgee80977053-oss/SuvdDent/actions/runs/51944809158/job/160603258443)
verified addendum metadata pagination at product `cb4d55b82ad411bb0c58c4a6e9b54747d01d4e64`,
head `56546111a5a2c93a2608854b562905c132eff9d0`. Backend passed 791, failed 0,
skipped 6. Flutter analysis was clean, widgets passed 323 with zero failures/skips,
synthetic client loopback passed 1/1 and functional and Doctor Web compiled.

Pending validation: patient profile GET/PUT schemas, explicit clinic zone
confirmation and Director service edits. Only PUTs supplying the original six
values in `expected` condition the write on a matching snapshot. Legacy omission
remains unconditional. Review conflicts before another save. PostgreSQL remains
unverified for this change. Production NO-GO.

## #134 verified and M02 Doctor review pending

[Run 51907912653, job 160486212992](https://github.com/bilgee80977053-oss/SuvdDent/actions/runs/51907912653/job/160486212992)
verified product `70af0165ffc273b0bd6445029940760c246f3070` at review head
`b10aa51d74c0c68c42a90a0025634aa632fca01f`. Director combined save and
patient notice navigation passed their checks. Release had zero warnings/errors.
Backend passed 791, failed 0, skipped 6. Flutter analysis was clean, widgets
passed 319 with zero failures/skips, and functional Web compiled. The separate
Director HTTP client test passed 1/1 against a synthetic server.

Pending on the successor: Director checks an own-clinic Doctor invitation
without disclosing codes or implying delivery. Doctor reads their own profile
and saves versioned weekly hours with explicit conflict reload. Phase A remains
25/100. Broader role and data-flow checks, approved database and browser
validation and device QA remain open. Production NO-GO.

## #133 Director directory and pending M02/M01 review

[Hosted #133 evidence](https://github.com/bilgee80977053-oss/SuvdDent/actions/runs/51906803665/job/160482659781)
covers product `d6248bb67c3b16185ce0235a5488213215e57c27` at review head
`fc706b033a30b3f0a82bfc7694b1c38008cf1285`. Release had zero warnings/errors.
Backend passed 790, failed 0, skipped 6. Flutter analysis was clean and widgets
passed 317 with zero failures/skips. Separate synthetic Director client HTTP
loopback passed 1/1. It used a fake server.

Pending validation on the successor branch: one versioned Director save for
profile and weekly hours (reject overlap, stale versions and out-of-scope edits),
plus patient notice → own appointment detail → refreshed notices. Phase A still
needs broader contract, role, sensitive-data and isolation evidence. Frozen #119
still requires approved exact-SHA PostgreSQL and authenticated browser checks
and device QA. No module acceptance, score change or release approval.

## Booking RC after #111

[Run 50660804498, job 156322907488](https://github.com/bilgee80977053-oss/SuvdDent/actions/runs/50660804498/job/156322907488) verified #111 at `ed15d950642bb854cb64895cbbc753f5300c6e6b`.
Backend had 788 passes, 0 failures and 6 opt-in skips. Flutter had 310 passes, 0 failures and 0 skips.
All four synthetic loopback checks and the Flutter Web release build passed.

The history and detail GET schemas and catalog retry changes on top of #111 await validation.
Separate operator approvals remain pending for disposable PostgreSQL checks on #97
(`ad7d2bad2f71f7df59a71f9b3c0d4da2c80838e2`) and browser E2E on #99
(`61570a30db1221767422eebb765b09590aef6d34`).

## P0 patient estimate GET (WIP)

Draft #72 at `993ae98d4fc085ebab02343e28af545338521865` is the base. Separate workflow review run [50011037495](https://github.com/bilgee80977053-oss/SuvdDent/actions/runs/50011037495) passed for that base, not this WIP.
Restore from an approved complete cache, then run the Release build and offline suite including Patient_estimate_is_private_uncached_and_never_a_payable_invoice before accepting this WIP.
Offline restore/build blocked by missing Npgsql EF provider and Microsoft.Bcl.Cryptography 10.0.16. Tests SKIP. PostgreSQL remains unverified.
Review #63 → #64 → #65 → #66 → #67 → #70 → #72. Keep workflow PRs separate. Next critical gate after offline validation is separately approved disposable PostgreSQL integration and concurrency verification.

## Branch and scope

Target branch: `feature/suvd-dent-backend-completion`, tracking
`origin/feature/suvd-dent-backend-completion`. This handover preserves the
completed working-tree implementation, adds agent-facing documentation, and
does not merge to `main` or deploy.
The implementation commit is `cd0c066`; the handover documentation is committed
separately.

The current branch contains an ASP.NET Core 10 API, EF Core SQLite and PostgreSQL
providers, an xUnit integration suite, guarded PostgreSQL tooling, and a Flutter
DEMO/LIVE client. The exact test outcomes and unapplied migration history are in
`DEVELOPMENT_CHECKPOINT.md`; ordered next work is in `DEVELOPMENT_ROADMAP.md`.

## Latest booking milestone

The isolated `dot/atomic-reschedule` review branch combines PRs #1–#4
and adds the patient reschedule endpoint and LIVE Flutter flow. The source
stays booked if the replacement cannot be confirmed. A successful move
retains the cancelled source, creates a linked replacement under the same
patient and clinic, and queues only eligible new notifications. A durable
request key protects retries; Flutter reloads slots after a conflict and does
not silently submit another move.

The provider-specific migration adds only `AppointmentReschedules` and its
constraints/index. No PostgreSQL server was contacted. The seventh
PostgreSQL migration requires its own approval and must not be run on any
unauthorized database. See `DEVELOPMENT_CHECKPOINT.md` for exact offline
evidence and remaining PostgreSQL/Flutter-to-backend validation.

## Clinical review overlay

The `dot/clinical-on-reschedule` branch stacks encounter access and
append-only audit metadata on the rescheduling candidate. It adds no clinical
API or treatment records. Its current combined snapshots have 18 SQLite and
8 PostgreSQL migrations; the original rescheduling history is unchanged.
Use this branch for offline review. The PostgreSQL live runners and fixtures
remain intentionally fenced at seven migrations, so this overlay is not for
a live rehearsal or application startup with the old PostgreSQL history.
Before clinical exposure, implement the audited treatment record and verify
role separation, amendments, scoped history and retention against the
[clinical acceptance criteria](backend/DentalApi/ClinicalHistoryAcceptance.md).

## Assigned treatment note draft

The `dot/treatment-encounter` branch adds one immutable treatment note per
started confirmed encounter. Only the assigned active doctor can sign or read
it, only with explicit opt-in in a Development/Testing host and in-memory
SQLite. Its scoped write and read audit are required before success. It adds
no history list, amendment, procedure/tariff snapshot, Flutter UI, or billing.
The combined source currently has 19 SQLite and 9 PostgreSQL migrations; both
clinical migrations remain outside the seven-migration live controls. See
[the draft API contract](backend/DentalApi/EncounterTreatmentApi.md).

## Signed addenda draft

The next isolated `dot/treatment-addenda` draft preserves the initial note
and lets its original, still-assigned clinician append a separate signed note
with a stable client UUID. A write and its `TreatmentAmended` audit commit
together; exact replay does not create another record. Retrieval is one keyed
addendum after a successful read audit. The in-memory-only gate is unchanged.
Source migration inventory is now 20 SQLite / 10 PostgreSQL, still outside the
seven-migration live workflow. No patient-wide history, billing or actual
database use was introduced.

## One-encounter addenda discovery draft

The isolated `dot/encounter-addenda-discovery` draft adds metadata-only pages
for a single encounter so its still-authorized original signer can locate
addenda without already knowing a UUID. It uses the existing synthetic
in-memory gate and commits an access audit before each page. No SQL model
migration, patient-wide browsing, Flutter integration or payment work was
included. See [the draft API contract](backend/DentalApi/EncounterTreatmentApi.md).

## Architecture

- `backend/DentalApi/Program.cs` composes controllers, DI, auth, rate limiting,
  health checks and provider selection.
- `Data/`, `Migrations/` and `Migrations/PostgreSql/` hold EF models and
  independent provider histories. Select `AppDbContext` for SQLite and
  `PostgreSqlAppDbContext` for PostgreSQL.
- Controllers expose clinic auth/patients/doctors/scheduling/locations,
  appointment booking, platform auth, staff/admin services, notifications and
  payment estimates. Services contain the business rules and ownership checks.
- Clinic JWTs and Platform JWTs are separate. Clinic claims are revalidated
  against active database users, clinic ownership, role and token version.
- `backend/DentalApi.IntegrationTests/` contains isolated in-memory SQLite,
  provider-model and offline safety tests. Live PostgreSQL tests are opt-in.
- `backend/scripts/` contains fixed-target PostgreSQL preflight, migration
  preparation/rehearsal and regression helpers.
- `mobile/lib/` contains the Flutter flow. DEMO uses synthetic data; LIVE requires
  explicit development API and clinic-ID configuration.

## Implemented workflows

- Clinic accounts, role-based auth, password hashing, patient self-service,
  profiles, doctor catalog, schedules, availability, clinic location/timezone
  verification and Platform account foundation.
- Notification preferences/outbox and phone verification challenge workflows.
- Patient booking discovery/create/list/detail with server-derived tenant
  identity, explicit time offsets, verified eligibility, snapshots, request-ID
  idempotency, concurrency protection and provider conflict mapping. Patients
  can cancel their own future appointments through the API and Flutter LIVE
  history. Repeated cancellation preserves the response without another
  notification event.
- SQLite migration preflights and overlap triggers; PostgreSQL composite
  doctor-service FK and GiST exclusion constraints. The PostgreSQL verifier
  safely accepts the EF-generated FK identifier's single trailing `~`.
- Mobile eight-stage demo/live booking flow and preliminary payment estimate.
  The estimate is explicitly non-final and does not charge or issue a receipt.

## Incomplete workflows and known limits

- No live PostgreSQL test, migration rehearsal or persistent database migration
  has been run for this handover. Model consistency and generated SQL checks are
  offline only.
- Current PowerShell helper tests could not execute because effective script
  policy is `Restricted`. The files parsed successfully; no policy bypass or
  change was attempted.
- Flutter analysis/tests and authorized live end-to-end checks were not run in
  this task.
- Payment settlement, gateway callbacks, refunds, invoices, eBarimt/legal
  receipts, approved tariff versioning/audit and payment reconciliation are not
  implemented. Do not call an estimate a payment or receipt.
- Same-version LIVE cancellation and rescheduling verification, clinic
  discovery/onboarding, audited clinical records and
  production-grade delivery/audit/operations require follow-up.
- Migration source history does not prove a deployed database is at that
  version. The exact provider histories are recorded in
  `DEVELOPMENT_CHECKPOINT.md`.

## Security boundaries and operator requirements

- Never put credentials, real connection strings, patient data or backups in
  source, command history, reports or artifacts.
- Tenant identity must come from validated claims and database ownership, never
  arbitrary request-supplied clinic IDs. Keep clinic and Platform token schemes
  separate.
- PostgreSQL startup is guarded, read-only when explicitly approved, and never
  migrates/seeds. SQLite startup may automatically migrate outside `Testing`;
  do not start against an unknown database.
- Live integration and migration rehearsal scripts are fixed to isolated local
  targets, but still include write-capable paths. Require explicit operator
  approval before running them.
- Do not apply SQLite SQL to PostgreSQL. Do not perform destructive database
  actions, modify real patient data, deploy, or merge this branch to `main`.

## Validation summary

At the original Windows handover on 2026-11-27, Release build succeeded with 0 warnings/errors; the offline
backend filter passed 520 tests with no failures or skips; both provider model
checks reported no pending changes; all four PowerShell files parsed. The
PowerShell helper tests were blocked by execution policy. Live PostgreSQL
validation was not performed. See `DEVELOPMENT_CHECKPOINT.md` for exact
commands, counts and limitations.

## Immediate next actions

1. Review the booking and clinical-access pull requests; do not merge into `main`.
2. Ask the database operator to validate the isolated PostgreSQL target and
   approve any read-only preflight separately from each write-capable operation.
3. Review SQL/preflight findings, apply only approved migrations to an isolated
   rehearsal database, then execute the approved live PostgreSQL test suite.
4. Verify Flutter booking, reschedule, retry and cancel end-to-end against the
   same reviewed backend revision on an authorized synthetic environment.
5. Continue from `DEVELOPMENT_ROADMAP.md`; keep financial and production work
   behind their own security, business and operator reviews.

## Flutter clinician adapter follow-up

`dot/clinician-mobile` adds a staged, read-only clinician client atop the
one-encounter API. It is not connected to the default Flutter app. Use
only mock HTTP for its unit tests, and keep credentials and returned
record contents out of logs and persistent storage. Backend development
gates and the authorized PostgreSQL rehearsal boundary are unchanged.
See `DEVELOPMENT_CHECKPOINT.md` for the 151 passing Flutter tests and the
remaining end-to-end acceptance work.

## Routine structured treatment target

The separate routine-tooth groundwork adds only internal domain validation:
visit scope has no tooth, and single-tooth scope requires a canonical
routine FDI identifier. It does not enable a procedure workflow or change
audited notes, prices, database schema or live controls. See
[validation scope and sources](backend/DentalApi/StructuredTreatmentTarget.md).

## Structured procedure validation draft

The separate structured-procedure draft combines a validated routine
tooth/visit target with server-resolved current encounter identity and an
active same-clinic catalog label. It is an internal, nonfinancial snapshot,
not authorization to perform or sign a procedure. No route, persistence,
schema, audit behavior, original note or price changed. See
[remaining authorization and signing gates](backend/DentalApi/StructuredTreatmentTarget.md).

## Internal performed-procedure write draft

`dot/performed-procedure` uses an assigned active doctor and the begun
confirmed visit's booked service only, with an active matching qualification
and active catalog entry. It signs an immutable nonfinancial item and audit
atomically in Testing in-memory SQLite only, with no route. Earlier notes
and addenda do not change. The draft source counts are 21 SQLite and 11
PostgreSQL; live PostgreSQL remains fenced at seven reviewed migrations.
See [the acceptance boundary](backend/DentalApi/StructuredTreatmentTarget.md).

## Performed-procedure synthetic HTTP acceptance

`dot/performed-http-acceptance` adds a single explicit opt-in POST for
Testing with in-memory SQLite only. Clinic JWT Doctor auth and the existing
assignment, booked service, qualification and audit-write transaction
remain in force. The signed response contains clinical fields only; replay
has no body and no reader, procedure price or billing is exposed.
[The clinical draft contract](backend/DentalApi/StructuredTreatmentTarget.md)
documents shape and rollout limits. No migration or real persistent target
was used.

## Same-encounter performed procedure reader

`dot/performed-procedure-read` adds bounded no-store pages of the
current assigned doctor's own signed records on just one encounter,
under the same opt-in Testing/in-memory gate as POST. It does not let
a reassigned clinician read another author's rows or access patient-wide
history. Each authorized page, including an empty one, requires a
metadata-only audit to commit before response. No schema or rollout changed.

## Invoice amount snapshot boundary

The internal amount calculator is not an issued invoice. It accepts already
priced same-currency line amounts; it does not pick a tariff or tax rule.
Next require approved effective tariffs and tax/rounding policy, then review
authorization, numbering, immutable persistence, verified settlement and
receipt lifecycle separately. No live gateway or patient records are needed
for reviewing this arithmetic slice.

## Settlement acceptance remains separate

Before using a matching capture in a real workflow, require an authorized
server verifier, independently bound transaction, verified finality,
atomic unique transaction claim and audit in the same transaction. The
internal comparison is not a trusted verifier, replay lock or settlement
record. Do not connect it to a callback body or use it to issue a receipt.

## Atomic settlement reservation

A reservation is not payment. Never use a process-local test store in
production. A durable implementation must bind both uniqueness and the
authorized ledger effect in one transaction, and treat uncertain commit
as unknown until reverified. The draft has neither API registration nor
a database/provider implementation.

## Synthetic SQLite settlement proof

Keep these tables and connections test-only. Runtime settlement still
needs a reviewed durable schema with equivalent key scope, trusted
provider verification and a committed ledger effect. No payment callback
read, financial record creation, tax receipt, migration or live PostgreSQL
is part of the fixture.

## Invoice draft boundary

Never construct approved pricing from client fields or mutable quote
values. Before issuance provide a verified server authority and effective
tariff history, clinic scope, tax/rounding policy, document numbering and a
durable transaction. This type merely compares explicit scope and
references. No invoice balance, settlement, receipt or production access.

## Receipt prerequisite / release boundary

Verify the immutable invoice identity and the committed ledger evidence
independently at an authorized server boundary. Carrier values are not
authentication. A successful prerequisite does not authorize a real
receipt; durable idempotent issuance, lifecycle rules, authority and legal
document requirements remain open. No runtime or provider connection is
introduced by these tests and the pure check.

## Draft review breakdown handoff

`InvoiceDraftReviewBreakdown.Project` has no route and performs no
authorization or pricing. It consumes an already scoped immutable draft.
Treat `reviewTotalUnits` as a display-only total, never an amount due;
parse integer unit strings exactly and apply the supplied scale for display.
The fixed label key intentionally carries no procedure name or patient data.
Do not expose the contract before a trusted store and an owner-bound audited
read policy exist. Do not lower the line guard by truncating the result.

## Flutter synthetic itemized draft review

The default app continues to use the existing booking price estimate. An
explicit review-only, release-disabled My Bookings composition can inject
a source for #44-format approved-price snapshot fixtures. The widget shows
one selected booking's ordered draft amounts and cannot pay, send, issue or
create a receipt. It does not persist amounts, call a backend invoice route,
derive price from the booked service, or display arbitrary patient/clinical
labels. The reader must bind the outcome to the selected booking; switching
booking, clinic, reader, history page or session removes the stale review.
Before enabling a real app entry, specify stored draft ownership, approved
pricing, audited access, cache policy and the separate invoice lifecycle.

## Resumed work: performed procedures in Flutter

Start review with #6, then #7 (which includes #5), and follow the declared
stack through #16. Validation-only #17 is not a merge candidate; its hosted
run 46120829550 verified the same source tree as #16. #18 enables offline
checks for stacked PRs without adding any deployment, write permission or
PostgreSQL access. The reconstructed Flutter adapter is independently
reviewable above #18. A synthetic HTTPS sign/read/replay check is a separate
milestone; do not present mocks as full client-to-server acceptance.

## Local clinician HTTP acceptance command

After locked Flutter package restore, set `SUVDDENT_FLUTTER_TOOL` to the local
Flutter executable and run the backend integration test project with
`--filter 'Category=ClinicalFlutterLoopback'`. Leave both PostgreSQL opt-in
variables absent. The harness only binds loopback and uses an ephemeral
certificate and in-memory fixtures. GitHub Actions run 46121334606 verified
the clinician HTTPS bridge on head `3f991cd`. It is not a substitute for device,
clinical UI, live PostgreSQL or production acceptance.

## Test-only anchor-bound patient period history

`dot/patient-period-history` limits one synthetic date-range page to the same
clinic/patient from a currently assigned anchor and the same doctor's own
signed visits. It discloses only visit ID and start UTC; any page is released
only after all anchor/returned-visit audit entries commit. Both explicit flags
and the Testing/in-memory gate are required. No broader production policy,
schema or real data is implied. See
[patient history acceptance](backend/DentalApi/PatientPeriodHistoryAcceptance.md).

## Flutter history follow-up

This integration combines the #20 clinician transport and #21 patient
history boundary. Its one-encounter anchor cannot be used to bypass the
same-clinic, same-patient, active-assignment and original-signer checks.
Do not persist returned history or enable this synthetic flow in default UI.

## Clinical note confirmation on the synthetic branch

Resolve an uncertain original note with the audited original GET. Keep the
same addendum UUID for an explicitly retried addendum; use its audited keyed
GET to reconcile uncertain results. The Flutter adapter verifies a suitable
Location for creation without following redirects. A separate cross-origin
browser deployment review must address Location exposure; no CORS expansion
or production route is implied by this work.

## Clinical selection prerequisite

The assigned list is Testing + in-memory SQLite only and explicitly off by
default. The authenticated static date bounds and page size are described
in the clinical history acceptance guide. The future Flutter selector should
use only server-returned encounter and booked service data and clear the
page on session changes; never ask a doctor to guess a patient or clinic ID.

## Assigned encounter mobile integration

The isolated acceptance stack combines #28 and #30 only on a review branch.
Its HTTPS harness uses the server-approved encounter and booked service
before signing. The default app route is unchanged.

## Clinician review entry

`ClinicianReviewEntry` is a standalone widget, disabled unless explicitly
enabled and always disabled in release. It requires a configured HTTPS
clinic, caller-owned transport factory and a bounded UTC period. It never
links from the default patient app. Preserve the panel's exact UUID until
an uncertain submission is reconciled, and dispose session data on logout.

## Note panel handoff

The panel owns no authentication credentials and stores no clinical data
outside the current widget. Existing original/addenda reads must remain
audited. Integrate it only into the opt-in clinician review flow initially;
do not enable it in default or release UI.

## Combined clinician review handoff

The explicitly enabled non-release clinician review shows notes/addenda
and performed procedures for one server-selected appointment. Keep both
tab widgets mounted for that selection so changing tabs cannot discard
an uncertain write. Keep back/selection navigation blocked while either
panel still owns an outstanding outcome. Logout intentionally clears the
entire ephemeral session without retrying or persisting either intent.
Do not link the entry from the default app or relax any server gate.
Before considering broader rollout, run combined hosted synthetic HTTPS
checks and review persistent-provider integrity separately.

## Combined review-shell validation

Run the ClinicalFlutterLoopback opt-in through the standard stacked CI.
The two panels are isolated from default/release routing, share the
selected encounter and authenticated transport, and preserve uncertain
writes while switching tabs. The native harness verifies only synthetic
SQLite and loopback TLS. Device/release and real PostgreSQL readiness
remain separate.

The synthetic native review acceptance now drives the visible procedure
and note tabs through the real backend. Keep its transport confined to the
ephemeral loopback host and retain the independent adapter acceptance.
The fixture checks the write and audit counts and verifies that tab changes
do not fetch additional data or leave clinical text visible after logout.
It does not unlock the default app, release UI, or persistent-provider use.


## Director full-replacement assignment regression

Keep existing inactive catalog assignments unchanged when a form updates
a different service; the backend rejects introducing or editing those
inactive rows. No schema or production work is involved. Review availability
and cross-clinic behavior with the hosted regression before release.

## Offline real-loopback rescheduling acceptance

The opt-in `FlutterLoopback` test drives the actual Flutter patient
rescheduling screen and ASP.NET endpoints together over local Kestrel, with
only synthetic fixtures and in-memory SQLite. See
[the offline invocation](backend/DentalApi.IntegrationTests/README.md#offline-flutter-to-api-appointment-acceptance-optional).
No default app, database target or CI execution policy was changed. This does
not replace the blocked live PostgreSQL acceptance, staging/device checks,
or end-to-end booking/cancellation UI coverage beyond the reschedule path.

## Director tariff request contract

Always include `minPrice` explicitly in create and update requests. Zero
requires explicit selection; an omitted minimum returns validation failure.
Maximum-price behavior and authorization are unchanged. This does not
establish tariff approval, audit/version policy or invoice issuance.

## Estimate privacy

Keep appointment-linked estimates uncached and scoped to the verified active
patient. Estimate UI must not infer a payable invoice, paid status or receipt.
The regression uses only an isolated fixture and does not invoke email.

## Keep pricing separate from billing

The mobile estimate DTO accepts only the authenticated quoted catalog
contract (including an unknown price). Do not reuse it for invoice balance,
payment, or receipt. Use a separate pinned invoice snapshot, verified
settlement and explicitly authorized receipt workflow when those exist.

## Five-tip candidate handoff

Review `dot/release-review-integrated` relative to #45. It composes #43
(clinician HTTPS and Director assignments), #23 (patient reschedule loopback),
#25 (tariff presence), and #38 (estimate privacy), with exact source commits
listed in DEVELOPMENT_CHECKPOINT.md. The candidate is a draft for review and
does not modify or retarget the original PRs. Do not separately reapply their
included ancestors if the combined candidate is chosen later.

CI has separate opt-in processes for `ClinicalFlutterLoopback` and
`FlutterLoopback`. Retain both gates: the former uses ephemeral localhost HTTPS
and in-memory SQLite; the latter uses its own isolated, synthetic test host.
Each process receives only its own test flag and the hosting fixtures own
their teardown. Do not supply PostgreSQL credentials or use external providers.
Persistent PostgreSQL, production, and merging to main require separate
release authorization and validation.

## Supplemental isolated review

Base this supplemental review on exact #46, not on the older siblings.
Hosted #46 passed both loopback gates; do not hide the distinct intermittent
local teardown observation. The harness waits for the UI history refresh
before disposal. The other two review items are the nonpayable panel's
narrow/high-text-scale accessibility and offline clinical migration source
checks. No runner scope, operational database access, receipt/payment
authority or production behavior is changed. Recheck this draft's own exact
CI outcomes instead of adding earlier standalone test counts.

## Invoice draft review fixture

`AddInvoiceDraftReviewFixture` lives only in the integration test assembly.
Do not move the controller into the application or expose it through a
feature flag. The opt-in Flutter loopback harness uses a fixture certificate
and local synthetic users only. A real invoice reader still needs an
approved durable store, issuance lifecycle, authorization and audit review.

The optional Flutter reader is restricted to native loopback HTTPS and does
not replace the default estimate. The dedicated integration case runs via
`Category=ClinicalFlutterLoopback` with `SUVDDENT_FLUTTER_TOOL` set to the
pinned Flutter binary; it shares the category with the two clinician cases.
No payment or store exists to test through this route.

The isolated academic runner and web entry are documented in
`ACADEMIC_DEMO.md`. The ephemeral data, loopback limits, explicit web
entry, and synthetic outbound sink must remain separate from production.

## Academic registration OTP follow-up (isolated review)

The stable academic package and `release/academic-mvp-v0.1` remain
separate. The follow-up adds the verification method and OTP screens,
provider-backed registration API and console-only classroom adapters.
Use [the OTP contract](backend/docs/REGISTRATION-OTP.md) and
[the academic demo instructions](ACADEMIC_DEMO.md). No live provider,
PostgreSQL, production deployment, or main/release merge is part of this
review. The existing verified-email requirement for booking is unchanged.
