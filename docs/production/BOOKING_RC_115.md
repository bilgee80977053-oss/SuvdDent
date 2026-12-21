# Dec 23 isolated patient booking RC checklist

## Functional code review draft [#119](https://github.com/bilgee80977053-oss/SuvdDent/pull/119)

**Product revision `5e4e76a191922d3fca9093dcab8846bcec8f11b3` · Full RC acceptance pending · Production NO-GO**

[Run 50739762518, job 156571992489](https://github.com/bilgee80977053-oss/SuvdDent/actions/runs/50739762518/job/156571992489) passed.
The [#120 workflow](https://github.com/bilgee80977053-oss/SuvdDent/blob/37815a74ac6b8d7eaef2a3d59d874150da6e26df/.github/workflows/booking-candidate.yml)
verified the parent chain and checked out #119. The offline .NET suite recorded 788 passes,
0 failures and 6 opt-in skips. PostgreSQL integration and concurrency were excluded separately.
Flutter analysis passed and 314 tests passed with no failures or skips. The focused keyboard
rerun counts once. Four synthetic API loopback checks and the Flutter Web release build passed.
These results cover a patient managing their own bookings in one clinic.

## Automated evidence for #119

Checked rows cover only the stated automated assertions. API line numbers refer to
[AppointmentApiTests.cs](../../backend/DentalApi.IntegrationTests/AppointmentApiTests.cs).
The job above and the linked tests supply the evidence. A changed candidate needs fresh results.

| Check | Evidence and limit | Remaining acceptance |
|---|---|---|
| [x] Sign-in and catalog | [Login and session expiry](../../mobile/test/live_api_test.dart#L918) and [catalog recovery](../../mobile/test/ux_refinement_test.dart#L217) cover manual retries, clearing stale state after 401 and retaining the chosen service through doctor 503. | Confirm sign-in and service/doctor selection in the browser journey below. |
| [x] Clinic-local availability | [Both slot reads](../../mobile/test/live_api_test.dart#L208), [selected-day retry](../../mobile/test/ux_refinement_test.dart#L152) and API lines 493–542 check local date, failure versus empty results, no-store and reschedule exclusions. | Confirm the displayed date and time against the clinic zone on a phone in a different zone. |
| [x] Create | [Timeout and throttling](../../mobile/test/live_api_test.dart#L1135) and API line 1357 cover one request ID, 201 creation, 200 replay and conflict on changed intent. | Verify one persisted booking after retry and competing requests on the approved provider. |
| [x] Reschedule | API lines 351, 624 and 676 cover loopback conflict, replay and rollback. [History retry](../../mobile/test/reschedule_appointment_test.dart#L541) avoids reposting a confirmed move. | Check original preservation on rejection and a single replacement on success in the provider journey. |
| [x] Cancel | API lines 767–824 and [client reconciliation](../../mobile/test/cancellation_test.dart#L304) cover repeat cancellation, queued notification count and server-confirmed status. | Reopen detail and history after cancellation and confirm the final state. Actual delivery remains outside scope. |
| [x] Catalog contract | [Catalog HTTP and Swagger test](../../backend/DentalApi.IntegrationTests/AppointmentApiTests.cs#L1189) verifies 200 arrays of `BookingServiceResponse` and `BookingDoctorResponse` and synthetic selection boundaries. | Confirm selection against the approved clinic catalog in the browser journey. |
| [x] Keyboard cancellation | [Widget test](../../mobile/test/cancellation_test.dart#L374) distinguishes two booking labels, tabs to the second, opens confirmation with Enter and dismisses with Escape without a write. | Verify spoken context and focus on real devices. WCAG conformance remains unassessed. |
| [x] Booking JSON | API lines 73, 97, 187, 493 and 1380 check success and 409 schemas, MVC versus domain 400 responses, slot pages and history/detail. [Flutter parsers](../../mobile/lib/live/models.dart#L139) consume these fields. | Compatibility is partial beyond these clients. Compare affected consumers with the [Phase A inventory](PHASE_A_API_INVENTORY.md) before extending compatibility claims. |
| [x] Synthetic privacy | API lines 549, 594, 792 and 1380 cover selected owner, other-patient and other-clinic reads or mutations, no-store and limited labels. | Keep the [Phase A sensitive-flow review](PHASE_A_FOUNDATION.md) open for real processing, storage, retention and provider decisions. |
| [x] Build | The job built .NET Release and functional Flutter Web Release and checked index, JavaScript and manifest files. | Build gate closed for this SHA. Browser execution and device behavior remain separate. |

## Open gates

- [ ] **Authenticated browser — blocked pending operator approval.** The job built the Web client only.
  Obtain approval for this SHA and a named isolated synthetic target. Record browser/version, matching API
  and client revisions, sign-in, selection, booking, move, cancellation and refreshed history with redacted results.
- [ ] **PostgreSQL — blocked pending separate approval.** Follow the [provider checklist](../../backend/DentalApi/ReschedulingAcceptance.md)
  for this SHA on disposable PostgreSQL 18. Record approved target and scope, migration state, integration
  and concurrency results and paired Flutter/API outcomes. Preflight, migrations, test writes and LIVE
  fixture use have separate boundaries. Keep the broader Phase A recovery rehearsal separate.
  The #97 PostgreSQL and #99 browser requests concerned other revisions. Neither received approval.
  Both checks require explicit approval for #119.
- [ ] **Phone QA — unverified.** Under the [client quality gate](ENTERPRISE_QUALITY.md), capture device, OS,
  browser, SHA and actual results for the same synthetic journey, local times, narrow layouts, scaled text,
  focus, touch and interruption/retry. Record defects and retest affected steps before sign-off.
- [ ] **Release — blocked.** Keep main, Preview, Live and Windows unchanged. No merge, deployment, real data,
  provider delivery or payment is authorized. Any release requires separate approval and evidence under the
  [roadmap](../../DEVELOPMENT_ROADMAP.md) and [expanded readiness framework](EXPANDED_READINESS.md).
  Booking evidence alone establishes neither enterprise readiness nor security certification.

## Historical evidence for #115 only

**Candidate [#115](https://github.com/bilgee80977053-oss/SuvdDent/pull/115) · `04a5547cdd5b1b1a220fce360cd2a5c673d1f49b`**

Automated synthetic checks passed. End-to-end acceptance remains open. Keep this candidate isolated.
The scope is one patient managing their own bookings in one clinic.

[Run 50698585130, job 156441991497](https://github.com/bilgee80977053-oss/SuvdDent/actions/runs/50698585130/job/156441991497)
succeeded. The [#116 workflow](https://github.com/bilgee80977053-oss/SuvdDent/blob/d85aba20b66b4de972381f487a1eee5838daee84/.github/workflows/booking-candidate.yml)
checked both PR parents and detached at #115. Its only change was the workflow.
Release backend regression had 788 passes, 0 failures and 6 unexecuted opt-ins.
Flutter analysis passed and 312 tests passed with 0 failures or skips.
The focused slot retry is included in 312. Four synthetic clinician and booking loopbacks passed separately.
PostgreSQL integration and concurrency were excluded by filter.
