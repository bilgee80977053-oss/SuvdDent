# Appointment API access

Observed in `AppointmentsController` and `AppointmentNotificationsController` and exercised by
`DentalApi.IntegrationTests/AppointmentApiTests.cs` using synthetic clinic logins.
Both controllers require the Patient role. Paths below are relative to
`/api/appointments` unless shown in full.

| Routes | Patient scope | Anonymous | Doctor, Nurse, Director, Accountant |
| --- | --- | --- | --- |
| GET services, doctors, slots | Clinic catalog and eligible availability | 401 | 403 |
| POST collection | Book for self in own clinic | 401 | 403 |
| GET me, GET /api/appointment-notifications/me | Own records only | 401 | 403 |
| GET {id}, GET {id}/reschedule-slots | Owner only, other patients receive 404 | 401 | 403 |
| POST {id}/reschedule, POST {id}/cancel | Owner only, other patients receive 404 | 401 | 403 |

The 404 cases cover another patient in the same clinic and a patient in a different
clinic. Denied access to a booked appointment leaves the appointment, reschedule
ledger and notification outbox unchanged. Creation also checks eligibility.
For example, an unverified patient email results in 403.

Receptionist permissions are unspecified. The clinic role enum has no Receptionist
entry. Nurse results apply only to Nurse.
