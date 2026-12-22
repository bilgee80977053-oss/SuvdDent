using DentalApi.Contracts;
using DentalApi.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace DentalApi.Controllers;

[ApiController, Authorize(Roles = "Patient")]
[Route("api/appointment-notifications")]
public sealed class AppointmentNotificationsController(AppointmentService appointments) : ControllerBase
{
    [HttpGet("me")]
    [ProducesResponseType<AppointmentStatusNotices>(StatusCodes.Status200OK)]
    [ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    public async Task<IActionResult> Mine(CancellationToken cancellationToken)
        => Ok(await appointments.ReadStatusNotices(
            int.Parse(User.FindFirst("clinicId")!.Value),
            int.Parse(User.FindFirst("userId")!.Value), cancellationToken));
}
