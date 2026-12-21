using DentalApi.Contracts;
using DentalApi.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;

namespace DentalApi.Controllers;

[ApiController, Authorize(Roles = "Patient")]
[Route("api/appointments")]
public sealed class AppointmentsController(AppointmentService appointments) : ControllerBase
{
    private int ClinicId => int.Parse(User.FindFirst("clinicId")!.Value);
    private int UserId => int.Parse(User.FindFirst("userId")!.Value);
    private IActionResult Respond(AppointmentResult result) => StatusCode(result.Status, result.Data);

    [HttpGet("services")]
    [ProducesResponseType<BookingServiceResponse[]>(StatusCodes.Status200OK)]
    public async Task<IActionResult> Services() => Respond(await appointments.Services(ClinicId));

    [HttpGet("doctors")]
    [ProducesResponseType<BookingDoctorResponse[]>(StatusCodes.Status200OK)]
    public async Task<IActionResult> Doctors([FromQuery] int serviceId) => Respond(await appointments.DoctorsForService(ClinicId, serviceId));

    [HttpGet("slots")]
    [ProducesResponseType<AppointmentSlotsResponse>(StatusCodes.Status200OK)]
    [ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    public async Task<IActionResult> Slots([FromQuery] int doctorProfileId, [FromQuery] int serviceId, [FromQuery] string? date) =>
        Respond(await appointments.Slots(ClinicId, UserId, doctorProfileId, serviceId, date));

    [HttpPost, BookingValidationMessage]
    [ProducesResponseType<AppointmentConflictResponse>(StatusCodes.Status409Conflict)]
    [ProducesResponseType<AppointmentResponse>(StatusCodes.Status200OK)]
    [ProducesResponseType<AppointmentResponse>(StatusCodes.Status201Created)]
    public async Task<IActionResult> Create(CreateAppointmentRequest request)
    {
        var result = await appointments.Create(ClinicId, UserId, request);
        return result.Status == 201 && result.Data is AppointmentResponse appointment
            ? CreatedAtAction(nameof(Get), new { id = appointment.Id }, appointment) : Respond(result);
    }

    [HttpGet("{id:int}/reschedule-slots")]
    [ProducesResponseType<AppointmentSlotsResponse>(StatusCodes.Status200OK)]
    [ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    public async Task<IActionResult> RescheduleSlots(int id, [FromQuery] string? date) =>
        Respond(await appointments.RescheduleSlots(ClinicId, UserId, id, date));

    [HttpPost("{id:int}/reschedule"), BookingValidationMessage]
    [ProducesResponseType<AppointmentConflictResponse>(StatusCodes.Status409Conflict)]
    [ProducesResponseType<AppointmentResponse>(StatusCodes.Status200OK)]
    public async Task<IActionResult> Reschedule(int id, RescheduleAppointmentRequest request) =>
        Respond(await appointments.Reschedule(ClinicId, UserId, id, request));

    [HttpPost("{id:int}/cancel")]
    [ProducesResponseType<AppointmentConflictResponse>(StatusCodes.Status409Conflict)]
    [ProducesResponseType<AppointmentResponse>(StatusCodes.Status200OK)]
    public async Task<IActionResult> Cancel(int id) =>
        Respond(await appointments.Cancel(ClinicId, UserId, id));

    [HttpGet("me")]
    [ProducesResponseType<AppointmentHistoryPage>(StatusCodes.Status200OK)]
    [ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    public async Task<IActionResult> Mine([FromQuery] int page = 1, [FromQuery] int pageSize = 20) =>
        Respond(await appointments.Read(ClinicId, UserId, null, page, pageSize));

    [HttpGet("{id:int}")]
    [ProducesResponseType<AppointmentHistoryResponse>(StatusCodes.Status200OK)]
    [ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    public async Task<IActionResult> Get(int id) => Respond(await appointments.Read(ClinicId, UserId, id));
}

internal sealed class BookingValidationMessageAttribute : ResultFilterAttribute
{
    public override void OnResultExecuting(ResultExecutingContext context)
    {
        // Keep MVC's field errors and expose the same safe message as service validation.
        if (context.Result is ObjectResult { StatusCode: 400, Value: ValidationProblemDetails problem })
            problem.Extensions.TryAdd("message", AppointmentService.InvalidRequestMessage);
    }
}
