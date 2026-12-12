# SuvdDent enterprise quality baseline

**2026-12-13 Asia/Ulaanbaatar · Phase 0 started · Production decision: NO-GO.**
This is an evidence and acceptance plan, not certification, legal advice, or authorization to release.
Use synthetic data only. No Preview, existing Live, Academic Windows artifact, main,
production database, real payment, or health record changes are in scope.

## Reference and first architecture audit

The reviewed source is [399fa8d](https://github.com/bilgee80977053-oss/SuvdDent/tree/399fa8d3c27e9e4f40db5a102ef1aeabdceb0b89),
the integrated candidate on draft PR #59. It descends from the original development
baseline 5ad45df (97 commits ahead at review). The comparison selects a source
reference only; neither the demo wiring nor its free-tier infrastructure is a production recommendation.

| Area | Verified from the candidate | Gap / next evidence |
| --- | --- | --- |
| API boundaries and dependency direction | `backend/DentalApi/Program.cs:92–93,129–159` wires DI and Problem Details. `Controllers/AppointmentsController.cs:9–43` handles typed appointment requests; `Services/AppointmentService.cs:10` carries an object payload. | Inventory route ownership and DTOs, compare contract snapshots including conflict versus Problem Details responses, and pin current behavior before adopting versioned/typed responses. Refactor only demonstrated couplings. |
| Identity and healthcare security | Clinic and Platform token validation are separated in `Program.cs:166–260`. `Controllers/AuthController.cs:667–693` issues a Clinic JWT for active users after password verification, including privileged roles; this reviewed route has no MFA gate. `Services/JwtService.cs:18–35` has no factor assurance claim. | P0 release blocker: audit both realms and all privileged entry points; design secure MFA enrollment, recovery, revocation, and existing-client rollout. No live authentication change as part of this baseline. |
| Appointment data | `Services/AppointmentService.cs:264–320` handles rescheduling and associated persistence in a provider-aware transaction. The prior PostgreSQL 18 CI rehearsal exercised two synthetic tenants, conflict, rollback and migration. | Keep both tenant authorization and database constraints; extend approved isolated tests to cancellation races, accidental delete guards, and restore timings. Do not treat synthetic checks as live evidence. |
| Clinical journal | `Clinical/PerformedProcedureService.cs:90–135` stages audit with treatment persistence. `Models/ClinicalAuditEvent.cs:3–15` records actor, time and action; `Services/EncounterTreatmentService.cs:103–131` adds a clinical note, but no separate governed amendment reason is persisted in the audit trail. | P0 release blocker: agree reason taxonomy with a clinic representative; design allowlisted reason codes and append-only access. Test tenant isolation, immutability and rollback without exposing clinical notes. No schema change in phase 0. |
| Financial integrity | Existing roadmap and API distinguish an estimate and verification/reservation from settled payment. | Define idempotency key ownership and immutable ledger semantics with synthetic provider doubles; assert concurrent retry, distinct charges, atomic rollback and reconciliation. No real payments, refunds or invoices before approval. |
| Diagnostics and deployment | `Services/GlobalExceptionHandler.cs:13–30` returns generic Problem Details and logs type plus trace. `Services/CloudDemoHost.cs:130–144` restricts logging for a demo, not for operational telemetry. | Phase-0 regression now inspects the handler's response and recorded structured log. It does **not** cover host/middleware/export logs. Next: synthetic pipeline redaction, baselined latency/error/health signals, alarms and runbooks. |
| Client and compatibility | Separate Flutter entry points for academic, functional and PWA modes; existing Preview acceptance covers loopback Flutter/API and Web build. | Screen readers, keyboard/focus, contrast, zoom/text scaling, physical browsers/devices and production-like UAT remain unverified. Keep current users' contracts stable with snapshots/deprecation policy. |

Phase 0 is **not** a comprehensive certification/security review. Complete the
dependency/ownership inventory, versioned OpenAPI baseline, PHI data-flow plus
role/action matrix (read, write, export, amend), and a synthetic environment
inventory before broad runtime changes. Track debt by risk, accountable role,
exit test and review; "not verified" is not "absent" unless shown on a named path.

## Standards crosswalk

| Reference | Evidence to collect |
| --- | --- |
| [ISO/IEC 25010:2023](https://www.iso.org/standard/78176.html) | Product risks, quality attribute scenarios and reproducible functional, reliability, maintainability, performance, security, interoperability and accessibility evidence. |
| [ISO/IEC 27001:2022](https://www.iso.org/standard/27001), [ISO 27799:2025](https://www.iso.org/standard/84647.html) | Organizational scope, risk owner/control selection, incident/backup drills and clinic data handling; need authorized organizational and clinical reviewers. No compliance claim based on engineering tests. |
| [OWASP ASVS 5.0.0 Level 2](https://asvs.owasp.org/) | Map applicable Web/API requirements to versioned test cases and manual review: auth/session, access control, validation, API, cryptography/config/secrets, privacy and sanitised telemetry. Record gaps and justified applicability decisions. |
| [OWASP MASVS](https://mas.owasp.org/MASVS/) | For native Android/iOS distribution, review storage/network/auth/platform/privacy controls on representative real devices; PWA uses Web controls and mobile browser acceptance, not a native MASVS pass. |
| [WCAG 2.2 AA](https://www.w3.org/TR/WCAG22/) | Automated checks plus manual keyboard, focus, contrast, accessible authentication and screen-reader walkthroughs. Record platforms, journey, success criterion and evidence. |

## Targets and measurement

All rows are **NOT MEASURED** for an approved production-like candidate and
agreed infrastructure. The owner/clinic must agree traffic, availability
boundaries, critical paths, regions, versions and data sizes before qualification.
Each retained result records UTC period, commit/artifact, configuration and
versions, environment, sample counts/limits, method, result and reviewer;
only synthetic or de-identified aggregates may enter the repository.

| Target | Measurement protocol |
| --- | --- |
| Availability ≥99.9% monthly | Successful user-journey synthetic probes / eligible probes in a calendar month. Track error/timeout, expose blind spots and pre-agree measurement windows and regional probe rules; probe without patient data; record an entire month, not CI uptime. |
| Critical API p95 ≤300 ms | End-to-end client-observed p95 **per endpoint**, with agreed concurrency/arrival profile, tenant mix, dataset size and warm/cold behavior on approved production-like equipment. Report errors, p99, throughput, duration and sample counts; test sustained load, bursts, saturation and recovery separately. |
| Critical business-logic branch coverage ≥90% | Define and version the specific booking, clinical amendment, permission and payment-ledger classes/branches. Collect merged .NET branch coverage on their unit/integration runs; publish covered/total per module. Review edge-case assertions and exclude generated code only with a recorded reason. |
| Unresolved critical/high vulnerabilities = 0 | Inventory direct/transitive .NET, Flutter, Node and built image components by digest. Triaged evidence from dependency/image scans, static review and authorized defensive test environments; scope/no false assurance and reviewer sign-off required. |
| RPO ≤5 minutes | Compare last restored application-consistent commit/record markers to the declared incident point on disposable production-like PostgreSQL/PITR restore. Record measured data-loss window and integrity checks; backup frequency alone is not proof. |
| RTO ≤60 minutes | Time from declared incident to verified service return (restore, validate, smoke workflows and verify monitoring), including rollback/roll-forward runbook actions. Report separately from RPO; retain repeated timed drill evidence. |

## Evidence gates before requesting a release decision

A missing, skipped or failed required gate is a blocker. Preserve failing
tests, assertions and original artifacts; do not inflate coverage or count
overlapping CI runs as independent passes. Historical checks never transfer to
a different release SHA.

1. **Source/quality:** all required exact-SHA CI passes: unit/integration/API
   contract/regression/E2E, concurrent failure cases, defensive security,
   recovery, accessibility and platform checks. Independent code and security
   reviewers sign off; current high/critical findings resolved and verified.
2. **Data/clinical:** migration safety + lock duration/rollback reviewed,
   recovery and PITR rehearsed, tenant boundaries and clinical business rules
   proven, role enforcement and privileged MFA demonstrated, audit actor/time/reason
   and append-only protections verified; records/retention and provider boundaries signed off.
3. **Operations:** load, stress and target measurements reviewed; backup, alerts,
   log redaction, operational access, incident procedures and deployment rollback
   tested; independent restoration evidence supports measured RPO/RTO.
4. **Approvals:** clinical representative accepts UAT against approved workflows;
   qualified professionals review Mongolia's applicable health/privacy and record
   obligations and document scope. No legal conclusion by this document. Owner
   explicitly approves the exact artifact and deployment plan; real patient
   data, real financial transactions, paid infrastructure and production DB/rollout
   remain separate authorization gates.

## Phase 0 evidence and reporting

- [Reference CI 4/4](https://github.com/bilgee80977053-oss/SuvdDent/actions/runs/48220742524):
  Flutter 293 PASS; .NET regression 758 PASS / 0 FAIL / 6 SKIP; Web/Docker build
  and synthetic API/gateway validation pass. These are historical results for
  399fa8d, not results for this new branch.
- [Reference PostgreSQL 18 rehearsal 1/1](https://github.com/bilgee80977053-oss/SuvdDent/actions/runs/48220742474):
  7→11 migration, two synthetic clinics, exactly one competing booking accepted,
  transaction rollback and two independent backup restores. No timed PITR or
  production data evidence.
- Keep the prior weighted [production readiness assessment](https://github.com/bilgee80977053-oss/SuvdDent/blob/dot/production-readiness-assessment/PRODUCTION_READINESS.md)
  as a dated baseline until its evidence is formally rescored. This phase neither
  increases the verified percentage nor supplies a new deadline.
- At 09:00, 15:00, 21:00 Asia/Ulaanbaatar, report changes, relevant exact-SHA tests,
  measured quality/security/integrity/coverage/performance and debt; distinguish
  unmeasured, failed, blocked and passed. Escalate material blockers privately,
  do not include credentials, patient identifiers, stack traces or unsafe detail.

### Phase-0 dependency triage

The initial .NET restore proved the API's IdentityModel dependency resolved
`Microsoft.Bcl.Cryptography` 10.0.2, reported high by NuGet audit
([Microsoft advisory](https://github.com/advisories/GHSA-jhxf-6qff-p2jg)).
Pin the minimum patched 10.x package (10.0.16) and run offline CI on the
official SDK 10.0.405 with a patched 10.0.16 runtime. Fail the CI build on
high/critical transitive NuGet findings or unreachable advisory data; do not
suppress findings. This is a .NET dependency gate, not a complete security scan.
Verify a future release image/runtime by digest and version; existing Preview,
Live and Windows artifacts were not rebuilt or changed.
