# Phase A: API entry-point inventory

77 attributed actions in 23 controllers; static source index for the Phase A candidate.
This lists declared routes and annotations, not effective access or proof of live exposure.
The auth column does not account for global middleware, service/ownership checks, compound policies or environment-specific gates.
Health checks, static/gateway surfaces, data contracts, schema, and all status and role combinations need separate coverage.

| Method | Path | Action | Declaration | Source |
|---|---|---|---|---|
| GET | `/api/Admin/ping` | `AdminController.Ping` | Policy annotation | [AdminController.cs:11](../../backend/DentalApi/Controllers/AdminController.cs#L11) |
| GET | `/api/admin/Doctors` | `AdminDoctorsController.List` | Policy annotation | [AdminDoctorsController.cs:15](../../backend/DentalApi/Controllers/AdminDoctorsController.cs#L15) |
| GET | `/api/admin/Doctors/eligible-users` | `AdminDoctorsController.EligibleUsers` | Policy annotation | [AdminDoctorsController.cs:20](../../backend/DentalApi/Controllers/AdminDoctorsController.cs#L20) |
| GET | `/api/admin/Doctors/{id:int}` | `AdminDoctorsController.Get` | Policy annotation | [AdminDoctorsController.cs:26](../../backend/DentalApi/Controllers/AdminDoctorsController.cs#L26) |
| POST | `/api/admin/Doctors` | `AdminDoctorsController.Create` | Policy annotation | [AdminDoctorsController.cs:36](../../backend/DentalApi/Controllers/AdminDoctorsController.cs#L36) |
| PUT | `/api/admin/Doctors/{id:int}` | `AdminDoctorsController.Update` | Policy annotation | [AdminDoctorsController.cs:45](../../backend/DentalApi/Controllers/AdminDoctorsController.cs#L45) |
| PUT | `/api/admin/Doctors/{id:int}/working-hours` | `AdminDoctorsController.UpdateHours` | Policy annotation | [AdminDoctorsController.cs:50](../../backend/DentalApi/Controllers/AdminDoctorsController.cs#L50) |
| GET | `/api/admin/services` | `AdminServicesController.List` | Policy annotation | [AdminServicesController.cs:50](../../backend/DentalApi/Controllers/AdminServicesController.cs#L50) |
| GET | `/api/admin/services/{serviceId:int}` | `AdminServicesController.Read` | Policy annotation | [AdminServicesController.cs:59](../../backend/DentalApi/Controllers/AdminServicesController.cs#L59) |
| POST | `/api/admin/services` | `AdminServicesController.Create` | Policy annotation | [AdminServicesController.cs:70](../../backend/DentalApi/Controllers/AdminServicesController.cs#L70) |
| PUT | `/api/admin/services/{serviceId:int}` | `AdminServicesController.Update` | Policy annotation | [AdminServicesController.cs:97](../../backend/DentalApi/Controllers/AdminServicesController.cs#L97) |
| POST | `/api/admin/services/{serviceId:int}/deactivate` | `AdminServicesController.Deactivate` | Policy annotation | [AdminServicesController.cs:123](../../backend/DentalApi/Controllers/AdminServicesController.cs#L123) |
| POST | `/api/admin/services/{serviceId:int}/activate` | `AdminServicesController.Activate` | Policy annotation | [AdminServicesController.cs:135](../../backend/DentalApi/Controllers/AdminServicesController.cs#L135) |
| GET | `/api/appointment-notifications/me` | `AppointmentNotificationsController.Mine` | Policy annotation | [AppointmentNotificationsController.cs:11](../../backend/DentalApi/Controllers/AppointmentNotificationsController.cs#L11) |
| GET | `/api/appointments/services` | `AppointmentsController.Services` | Policy annotation | [AppointmentsController.cs:16](../../backend/DentalApi/Controllers/AppointmentsController.cs#L16) |
| GET | `/api/appointments/doctors` | `AppointmentsController.Doctors` | Policy annotation | [AppointmentsController.cs:19](../../backend/DentalApi/Controllers/AppointmentsController.cs#L19) |
| GET | `/api/appointments/slots` | `AppointmentsController.Slots` | Policy annotation | [AppointmentsController.cs:22](../../backend/DentalApi/Controllers/AppointmentsController.cs#L22) |
| POST | `/api/appointments` | `AppointmentsController.Create` | Policy annotation | [AppointmentsController.cs:26](../../backend/DentalApi/Controllers/AppointmentsController.cs#L26) |
| GET | `/api/appointments/{id:int}/reschedule-slots` | `AppointmentsController.RescheduleSlots` | Policy annotation | [AppointmentsController.cs:34](../../backend/DentalApi/Controllers/AppointmentsController.cs#L34) |
| POST | `/api/appointments/{id:int}/reschedule` | `AppointmentsController.Reschedule` | Policy annotation | [AppointmentsController.cs:38](../../backend/DentalApi/Controllers/AppointmentsController.cs#L38) |
| POST | `/api/appointments/{id:int}/cancel` | `AppointmentsController.Cancel` | Policy annotation | [AppointmentsController.cs:42](../../backend/DentalApi/Controllers/AppointmentsController.cs#L42) |
| GET | `/api/appointments/me` | `AppointmentsController.Mine` | Policy annotation | [AppointmentsController.cs:46](../../backend/DentalApi/Controllers/AppointmentsController.cs#L46) |
| GET | `/api/appointments/{id:int}` | `AppointmentsController.Get` | Policy annotation | [AppointmentsController.cs:50](../../backend/DentalApi/Controllers/AppointmentsController.cs#L50) |
| GET | `/api/clinical/appointments/assigned` | `AssignedEncounterAcceptanceController.List` | Policy annotation | [AssignedEncounterAcceptanceController.cs:16](../../backend/DentalApi/Controllers/AssignedEncounterAcceptanceController.cs#L16) |
| POST | `/api/Auth/register` | `AuthController.Register` | No explicit annotation; review | [AuthController.cs:84](../../backend/DentalApi/Controllers/AuthController.cs#L84) |
| POST | `/api/Auth/registration-code` | `AuthController.RequestRegistrationCode` | No explicit annotation; review | [AuthController.cs:250](../../backend/DentalApi/Controllers/AuthController.cs#L250) |
| POST | `/api/Auth/resend-code` | `AuthController.ResendCode` | No explicit annotation; review | [AuthController.cs:257](../../backend/DentalApi/Controllers/AuthController.cs#L257) |
| POST | `/api/Auth/verify` | `AuthController.Verify` | No explicit annotation; review | [AuthController.cs:357](../../backend/DentalApi/Controllers/AuthController.cs#L357) |
| POST | `/api/Auth/verify-email` | `AuthController.VerifyEmail` | No explicit annotation; review | [AuthController.cs:368](../../backend/DentalApi/Controllers/AuthController.cs#L368) |
| POST | `/api/Auth/forgot-password` | `AuthController.ForgotPassword` | No explicit annotation; review | [AuthController.cs:501](../../backend/DentalApi/Controllers/AuthController.cs#L501) |
| POST | `/api/Auth/reset-password` | `AuthController.ResetPassword` | No explicit annotation; review | [AuthController.cs:599](../../backend/DentalApi/Controllers/AuthController.cs#L599) |
| POST | `/api/Auth/login` | `AuthController.Login` | No explicit annotation; review | [AuthController.cs:667](../../backend/DentalApi/Controllers/AuthController.cs#L667) |
| GET | `/api/Auth/me` | `AuthController.Me` | Policy annotation | [AuthController.cs:697](../../backend/DentalApi/Controllers/AuthController.cs#L697) |
| GET | `/api/locations` | `LocationsController.List` | Policy annotation | [ClinicLocationController.cs:12](../../backend/DentalApi/Controllers/ClinicLocationController.cs#L12) |
| GET | `/api/locations/{province}/districts` | `LocationsController.Districts` | Policy annotation | [ClinicLocationController.cs:14](../../backend/DentalApi/Controllers/ClinicLocationController.cs#L14) |
| POST | `/api/locations/timezone-suggestion` | `LocationsController.Suggest` | Policy annotation | [ClinicLocationController.cs:17](../../backend/DentalApi/Controllers/ClinicLocationController.cs#L17) |
| GET | `/api/Clinic/me/location` | `ClinicLocationController.Get` | Policy annotation | [ClinicLocationController.cs:31](../../backend/DentalApi/Controllers/ClinicLocationController.cs#L31) |
| PUT | `/api/Clinic/me/location` | `ClinicLocationController.Update` | Policy annotation | [ClinicLocationController.cs:37](../../backend/DentalApi/Controllers/ClinicLocationController.cs#L37) |
| POST | `/api/Clinic/me/timezone-confirmation` | `ClinicLocationController.Confirm` | Policy annotation | [ClinicLocationController.cs:40](../../backend/DentalApi/Controllers/ClinicLocationController.cs#L40) |
| GET | `/api/Doctors` | `DoctorsController.List` | Policy annotation | [DoctorsController.cs:16](../../backend/DentalApi/Controllers/DoctorsController.cs#L16) |
| GET | `/api/Doctors/{id:int}` | `DoctorsController.Get` | Policy annotation | [DoctorsController.cs:19](../../backend/DentalApi/Controllers/DoctorsController.cs#L19) |
| GET | `/api/Doctors/me` | `DoctorsController.Me` | Policy annotation | [DoctorsController.cs:27](../../backend/DentalApi/Controllers/DoctorsController.cs#L27) |
| PUT | `/api/Doctors/me` | `DoctorsController.Update` | Policy annotation | [DoctorsController.cs:35](../../backend/DentalApi/Controllers/DoctorsController.cs#L35) |
| PUT | `/api/Doctors/me/working-hours` | `DoctorsController.UpdateHours` | Policy annotation | [DoctorsController.cs:40](../../backend/DentalApi/Controllers/DoctorsController.cs#L40) |
| POST | `/api/clinical/appointments/{appointmentId:int}/treatment` | `EncounterTreatmentController.Sign` | Policy annotation | [EncounterTreatmentController.cs:53](../../backend/DentalApi/Controllers/EncounterTreatmentController.cs#L53) |
| GET | `/api/clinical/appointments/{appointmentId:int}/treatment` | `EncounterTreatmentController.Read` | Policy annotation | [EncounterTreatmentController.cs:71](../../backend/DentalApi/Controllers/EncounterTreatmentController.cs#L71) |
| POST | `/api/clinical/appointments/{appointmentId:int}/treatment/addenda` | `EncounterTreatmentController.SignAddendum` | Policy annotation | [EncounterTreatmentController.cs:86](../../backend/DentalApi/Controllers/EncounterTreatmentController.cs#L86) |
| GET | `/api/clinical/appointments/{appointmentId:int}/treatment/addenda/{requestId:guid}` | `EncounterTreatmentController.ReadAddendum` | Policy annotation | [EncounterTreatmentController.cs:106](../../backend/DentalApi/Controllers/EncounterTreatmentController.cs#L106) |
| GET | `/api/clinical/appointments/{appointmentId:int}/treatment/addenda` | `EncounterTreatmentController.ListAddenda` | Policy annotation | [EncounterTreatmentController.cs:121](../../backend/DentalApi/Controllers/EncounterTreatmentController.cs#L121) |
| GET | `/api/notification-preferences/me` | `NotificationPreferencesController.Get` | Policy annotation | [NotificationPreferencesController.cs:15](../../backend/DentalApi/Controllers/NotificationPreferencesController.cs#L15) |
| PUT | `/api/notification-preferences/me` | `NotificationPreferencesController.Put` | Policy annotation | [NotificationPreferencesController.cs:22](../../backend/DentalApi/Controllers/NotificationPreferencesController.cs#L22) |
| GET | `/api/clinical/appointments/{appointmentId:int}/patient-history` | `PatientHistoryAcceptanceController.List` | Policy annotation | [PatientHistoryAcceptanceController.cs:16](../../backend/DentalApi/Controllers/PatientHistoryAcceptanceController.cs#L16) |
| GET | `/api/Patients/me` | `PatientsController.GetMyProfile` | Policy annotation | [PatientsController.cs:33](../../backend/DentalApi/Controllers/PatientsController.cs#L33) |
| POST | `/api/Patients/me` | `PatientsController.CreateMyProfile` | Policy annotation | [PatientsController.cs:67](../../backend/DentalApi/Controllers/PatientsController.cs#L67) |
| PUT | `/api/Patients/me` | `PatientsController.UpdateMyProfile` | Policy annotation | [PatientsController.cs:126](../../backend/DentalApi/Controllers/PatientsController.cs#L126) |
| GET | `/api/appointments/{appointmentId:int}/payment-estimate` | `PaymentEstimatesController.Get` | Policy annotation | [PaymentEstimatesController.cs:36](../../backend/DentalApi/Controllers/PaymentEstimatesController.cs#L36) |
| POST | `/api/appointments/{appointmentId:int}/payment-estimate/email` | `PaymentEstimatesController.SendEstimateEmail` | Policy annotation | [PaymentEstimatesController.cs:83](../../backend/DentalApi/Controllers/PaymentEstimatesController.cs#L83) |
| GET | `/api/clinical/appointments/{appointmentId:int}/performed-procedures` | `PerformedProcedureAcceptanceController.List` | Policy annotation | [PerformedProcedureAcceptanceController.cs:27](../../backend/DentalApi/Controllers/PerformedProcedureAcceptanceController.cs#L27) |
| POST | `/api/clinical/appointments/{appointmentId:int}/performed-procedures` | `PerformedProcedureAcceptanceController.Sign` | Policy annotation | [PerformedProcedureAcceptanceController.cs:47](../../backend/DentalApi/Controllers/PerformedProcedureAcceptanceController.cs#L47) |
| GET | `/api/phone-verification/me` | `PhoneVerificationController.Get` | Policy annotation | [PhoneVerificationController.cs:18](../../backend/DentalApi/Controllers/PhoneVerificationController.cs#L18) |
| POST | `/api/phone-verification/me/request` | `PhoneVerificationController.RequestCode` | Policy annotation | [PhoneVerificationController.cs:22](../../backend/DentalApi/Controllers/PhoneVerificationController.cs#L22) |
| POST | `/api/phone-verification/me/confirm` | `PhoneVerificationController.Confirm` | Policy annotation | [PhoneVerificationController.cs:27](../../backend/DentalApi/Controllers/PhoneVerificationController.cs#L27) |
| POST | `/api/platform/auth/register` | `PlatformAuthController.Register` | Explicit anonymous | [PlatformAuthController.cs:13](../../backend/DentalApi/Controllers/PlatformAuthController.cs#L13) |
| POST | `/api/platform/auth/login` | `PlatformAuthController.Login` | Explicit anonymous | [PlatformAuthController.cs:15](../../backend/DentalApi/Controllers/PlatformAuthController.cs#L15) |
| POST | `/api/platform/auth/resend-verification` | `PlatformAuthController.Resend` | Explicit anonymous | [PlatformAuthController.cs:17](../../backend/DentalApi/Controllers/PlatformAuthController.cs#L17) |
| POST | `/api/platform/auth/verify` | `PlatformAuthController.Verify` | Explicit anonymous | [PlatformAuthController.cs:19](../../backend/DentalApi/Controllers/PlatformAuthController.cs#L19) |
| POST | `/api/platform/auth/forgot-password` | `PlatformAuthController.Forgot` | Explicit anonymous | [PlatformAuthController.cs:21](../../backend/DentalApi/Controllers/PlatformAuthController.cs#L21) |
| POST | `/api/platform/auth/reset-password` | `PlatformAuthController.Reset` | Explicit anonymous | [PlatformAuthController.cs:23](../../backend/DentalApi/Controllers/PlatformAuthController.cs#L23) |
| GET | `/api/platform/auth/me` | `PlatformAuthController.Me` | Policy annotation | [PlatformAuthController.cs:25](../../backend/DentalApi/Controllers/PlatformAuthController.cs#L25) |
| GET | `/api/admin/Doctors/{doctorId:int}/services` | `DoctorServicesController.Get` | Policy annotation | [SchedulingControllers.cs:13](../../backend/DentalApi/Controllers/SchedulingControllers.cs#L13) |
| PUT | `/api/admin/Doctors/{doctorId:int}/services` | `DoctorServicesController.Put` | Policy annotation | [SchedulingControllers.cs:15](../../backend/DentalApi/Controllers/SchedulingControllers.cs#L15) |
| GET | `/api/Patients/me/availability` | `PatientAvailabilityController.Get` | Policy annotation | [SchedulingControllers.cs:27](../../backend/DentalApi/Controllers/SchedulingControllers.cs#L27) |
| PUT | `/api/Patients/me/availability` | `PatientAvailabilityController.Put` | Policy annotation | [SchedulingControllers.cs:29](../../backend/DentalApi/Controllers/SchedulingControllers.cs#L29) |
| GET | `/api/Services` | `ServicesController.Get` | No explicit annotation; review | [ServicesController.cs:14](../../backend/DentalApi/Controllers/ServicesController.cs#L14) |
| GET | `/api/admin/staff/doctors` | `DirectorStaffController.Doctors` | Policy annotation | [StaffInvitationsController.cs:16](../../backend/DentalApi/Controllers/StaffInvitationsController.cs#L16) |
| POST | `/api/admin/staff/invite-doctor` | `DirectorStaffController.InviteDoctor` | Policy annotation | [StaffInvitationsController.cs:24](../../backend/DentalApi/Controllers/StaffInvitationsController.cs#L24) |
| POST | `/api/staff-invitations/accept` | `StaffInvitationAcceptanceController.Accept` | Explicit anonymous | [StaffInvitationsController.cs:41](../../backend/DentalApi/Controllers/StaffInvitationsController.cs#L41) |
