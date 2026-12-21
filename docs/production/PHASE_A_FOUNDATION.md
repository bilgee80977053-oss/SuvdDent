# Phase A: API contracts, permissions and integrity

Scope: isolated development only, starting from Product Expansion PR #64
(`aee1e76`). See the [static API entry-point index](PHASE_A_API_INVENTORY.md)
for all 77 attributed controller actions. This is the route audit starting
point, not acceptance for every validation failure or deployment mode.

## Reviewed contract slices and compatibility

| Slice | Input / validation | Identity and scope | Response / negative contract / work remaining |
| --- | --- | --- | --- |
| Director staff reads | No caller clinic selector; path ID only for individual doctor profile | Active Clinic token, Director, stored clinic; neither Platform identity nor patient granted | Typed staff/doctor JSON with existing approved fields; no-store on four management reads. Directory 200/401/403, doctor item generic 404 outside scope. Tested with synthetic clinics; verify deployed headers only after approval. |
| Doctor invitation / activation | `InviteDoctorRequest` data annotations; acceptance has clinic, email, expiring code and password | Director of current clinic can invite Doctor only; invitee acceptance validates invitation | Existing neutral response, retry cap, non-promotion, expiry and replay protections. Document 400 framework validation versus business failure; no response changes in this PR. |
| Patient profile / booking | Typed models; validation at API and domain boundary; booking request ID | Current active patient; ownership and same-clinic entity lookups; no client tenant header grants access | Preserve current 400/404/409 and non-disclosing data fields. Pair cancellation/reschedule/rollback with provider-specific tests. |
| Clinic vs Platform authentication | Separate endpoints, claims and token policy, with current store validation; credential flows rate-limited where configured | Clinic validates active user, stored role, scope and token version. Platform patient linkage does not grant staff access | MFA and recovery hardening are Phase B. Inventory session expiry/revocation and unauthenticated rate limits by entry point. |
| Clinical treatment/history | Encounter/procedure DTOs, assigned encounter and environment gates | Doctor-only plus same-clinic assigned encounter; some flows restricted to synthetic acceptance | Keep metadata audit and PHI redaction; amendment reason, download/export and cross-mode acceptance still required. |
| Payment estimate | Appointment ID, optional send action; not a settlement | Active Patient and owned appointment; destination derived from stored verified address | Generic not-found; nonfinal estimate. Verify email-minimum fields and consent rules with synthetic provider; do not assume estimate grants payment access. |

Use [RFC 9457](https://www.rfc-editor.org/rfc/rfc9457.html) for the compatible API
error target. Current shapes include framework validation, legacy `error` or
`message`, generic 401/403, domain conflict, and sanitized 500 Problem Details.
Before converting an existing route, freeze its Flutter/backend contract,
define stable type/code/status plus safe trace correlation, and introduce a
versioned/negotiated contract or an audited backward-compatible adapter.
No catching exceptions to return 200; no exception text or PHI in client errors.
The four staff management reads now declare typed success; error bodies remain
compatible. [RFC 9111](https://www.rfc-editor.org/rfc/rfc9111.html#section-5.2.2.5)
is the no-store reference; the header alone does not verify intermediary
behavior, device storage or data minimization.

### Authentication response privacy and client compatibility

Clinic and Platform MVC authentication responses use `Cache-Control: no-store`,
including automatic validation errors. This protects the login token and
authenticated identity responses without changing their JSON or HTTP status.
It does not apply to middleware-only responses or govern client storage.

- Clinic Flutter consumes the existing login DTO and OTP receipt/error keys
  (`userId`, `registrationToken`, `reason`, `retryAfterSeconds`). Preserve
  those keys, existing status codes, and the OTP `Retry-After` header.
- Preserve the legacy registration `{ error }` response and framework
  `application/problem+json` validation separately. Do not normalize either
  without a separate compatibility decision.
- Regression scope: clinic login and authenticated identity, the Clinic and
  Platform framework validation paths, and explicit Clinic registration
  validation. Existing OTP tests remain the evidence for the receipt,
  cooldown and delivery failure. These checks use synthetic SQLite fixtures;
  provider caching, session storage, enumeration resistance, and MFA are
  separate acceptance gates.

## Role/action boundary matrix (observed; not new authority)

| Actor | Current safe interpretation / rule |
| --- | --- |
| Director (clinic admin) | Own clinic's staff directory/invitations, doctor, working-hours and tariff administration. Not implicitly a treating clinician. Current role name is Director, not a new Admin role. |
| Doctor | Own profile/hours where allowed, assigned encounter only for clinical access, branch/mode guards still apply. Not a staff administrator. |
| Patient | Own active profile, appointments, notifications, estimates only where allowed; no staff/admin directory. |
| Nurse | Existing role does not imply reception; administrative directory denied in regression. Clinical delegated work scope needs validation. |
| Accountant | Existing identity role; no assumed access to clinical contents, staff administration or settlement. |
| Receptionist | Proposed, not a granted production role; confirm scope for schedule, demographic minimum and handoffs before granting rights. |
| Platform / multi-clinic operator | Separate audience and policy. No implicit patient records access, cross-clinic staff role, or shared-clinic enrollment. |
| Anonymous / invited user | Only declared/validated public flows; no staff directory. Invitation validity is not an authenticated role. |

### Booking to encounter and addenda discovery

| Identity | Patient booking API | GET /api/clinical/appointments/assigned | GET /api/clinical/appointments/{appointmentId}/treatment/addenda |
| --- | --- | --- | --- |
| Clinic Patient | Self in stored clinic | 403 | 403 even for own booking |
| Clinic Doctor | 403 | Eligible assigned rows only | Own original on eligible assignment only, otherwise 404 |
| Clinic Director | 403 | 403 | 403 |
| Clinic Nurse | 403 | 403 | 403 |
| Clinic Accountant | 403 | 403 by role guard | 403 verified for the same-clinic addenda collection in #121 |
| System identity alone | Separate authentication scheme | No Clinic Doctor authority | No Clinic Doctor authority |
| Platform-only session | Separate authentication scheme | 401 verified in #123 | 401 verified in #123 |
| Anonymous | 401 | 401 | 401 |
| Receptionist | Undefined | Undefined | Undefined |

These are controller rules for valid requests. Other Platform-only and Accountant clinical
cases remain source review only. No reception or delegation policy is implied.

- #123 [Hosted job 156758559585](https://github.com/bilgee80977053-oss/SuvdDent/actions/runs/50796190532/job/156758559585) verified `93c06adcd0880e1c8f85a80f68abaa931f12835c`.
  `PlatformAccountTests.Platform_session_cannot_read_assigned_encounters_treatment_or_addenda`
  passed once. A synthetic Platform login could read its own profile. GET requests for
  assigned appointments, treatment, the addenda collection and individual addendum
  returned 401 with empty bodies and produced no `HistoryRead` event. The eligible
  assigned Doctor read the populated data on all four routes.
- [Booking evidence](../../backend/APPOINTMENT_AUTHORIZATION.md) covers AppointmentsController
  and AppointmentApiTests. Booking ownership gives no clinical read right.
  ClinicalEncounterAccess.AssignedEncounters joins stored clinic, active patient,
  active doctor profile and active Doctor user. Only confirmed appointments whose
  start has arrived qualify. A future or cancelled booking cannot qualify.
- AssignedEncounterAcceptanceController requires both AssignedEncounterAcceptance
  and PerformedProcedureAcceptance in Testing with memory SQLite. AssignedEncounterListService
  also filters by UTC range, active service and active doctor-service link.
  AssignedEncounterAcceptanceTests covers bounded rows and failed audit.
- EncounterTreatmentController.ListAddenda independently requires ClinicalTreatment
  in Development or Testing with memory SQLite. Disabled routes return 404 for a Doctor.
  EncounterTreatmentService.ListAddendaAsync checks page 1–1000 and size 1–50
  before scope, requires original authorship, and commits HistoryRead before
  releasing requestId and signedUtc per item. Storage failure returns 503.
  EncounterTreatmentTests.Addenda_discovery_* covers pagination and audit failure.
  Denial assertions check anonymous, patient owner, Director, Nurse, Accountant, unassigned
  and foreign doctors against populated data, including hidden references, retained
  addenda and zero HistoryRead events before successful reads.
  [Hosted job 156725842605](https://github.com/bilgee80977053-oss/SuvdDent/actions/runs/50786510930/job/156725842605) verified #121 at `2891f952b7396c2d6b2782a7fcccfa7a1e14fee2`.
  Only the Accountant collection denial adds evidence.
  These separate fixtures do not verify an end-to-end booking transition.

One person working across distinct clinics is a separate product decision.
Preserve one clinic-scoped role per current staff account until approved; don't
infer a shared identity from multiple locations, and don't reuse patient linking.
Do not confuse a disabled Director's revoked token with a multi-clinic membership test.

## Sensitive data-flow inventory

- **Identity:** credential request → rate/validation → stored hash/verification
  state → clinic or platform session. Sender uses a purpose-limited recipient.
  Never allow passwords, OTPs or full tokens in any diagnostics.
- **Profile and booking:** authenticated clinic/user → tenant and ownership
  queries → patient/appointment storage → minimum client DTO; outbox follows a
  successful transaction. Test cancellation, concurrent booking and rollback.
- **Clinical:** assigned encounter → signed content and append-only audit within
  transaction → authorized read; notes and diagnoses are sensitive. Audit retains
  actor/time/action metadata; approved amendment reason remains a requirement.
- **Notifications:** outbox stores recipient/content, dispatcher rechecks state
  and destination; provider and mailbox are additional trust boundaries.
  Retention and unknown delivery state require review. Estimate email is a
  separate direct-send path; no real destination testing in this PR.
- **Backups and diagnostics:** only synthetic data in CI/artifacts; separate
  privileges for recovery, metrics and application users. Verify exports,
  provider/backup persistence, encryption and retention in later approved work.

## Evidence gates, PR order and effort

Review foundation #63 first, expansion #64 second, then this stacked branch.
Do not treat review order as authorization to merge to the Preview base.
Use a separate approved integration reference before any future combined merge;
re-run exact-head CI if base changes. No existing PR or branch was merged here.
Only owned PostgreSQL 18 CI fixtures (isolated cloud integration and private
socket recovery) are enabled for this branch; no Neon or user database inputs.

| Phase A criterion | Weight | Acceptance evidence required for full credit |
| --- | ---: | --- |
| Contracts and compatible error handling | 25 | Route inventory plus input/output, negative matrix, client compatibility for all affected entry points |
| Role and permission matrix | 15 | In-scope actions reviewed by role, with clinical/owner choices recorded and denied paths tested |
| Sensitive data flow | 15 | Source, processing, storage, export and retention review including providers and deployment modes |
| Tenant isolation and regressions | 20 | Positive/negative fixture checks across scoped domains, including cache, session and two clinics |
| PostgreSQL validation | 20 | Exact contribution integration and 7→11 recovery runs, evidence for isolated targets; other opt-in lanes enumerated separately |
| Dependency/review order | 5 | Exact heads, review order and protected-state verification |

Phase A earned points use only completed criteria. Initial accepted slice is
the 5-point stack/order criterion; partial route/matrix work earns no whole
criterion credit. Record exact PostgreSQL CI outcomes before adding its points.
The whitelist and revocation tests are evidence for one boundary, not approval
for all clinical domains. Plan remaining Phase A engineering at **48–88
person-hours** (low confidence): contracts 16–28, role/flow review 14–26,
isolation and client regressions 12–22, repeatable fixture/evidence work 6–12.
This is a scoped engineering budget, not calendar time; excludes clinic/policy
wait, production approval, broader Phase B–D and the 18-module programme.
