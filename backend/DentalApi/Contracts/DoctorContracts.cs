using System.ComponentModel.DataAnnotations;
using System.Text.Json.Serialization;

namespace DentalApi.Contracts;

public record DoctorDetails(
    [Required, StringLength(200)] string Specialty,
    [Range(1900, 2100)] int PracticeStartYear,
    [StringLength(4000)] string? Biography,
    [StringLength(300)] string? PhotoPath);

public record CreateDoctorRequest(
    [Range(1, int.MaxValue)] int UserId,
    [Required] DoctorDetails Profile,
    bool IsPublished = false);

public record UpdateDoctorRequest(Guid Version, [Required] DoctorDetails Profile);
public record ManageDoctorRequest(Guid Version, [Required] DoctorDetails Profile,
    [property: JsonRequired] bool IsPublished, [property: JsonRequired] bool IsActive);

// Sunday and midnight are valid explicit zeros, never defaults for missing JSON.
public record WorkingHoursInput(
    [property: JsonRequired] [Range(0, 6)] int DayOfWeek,
    [property: JsonRequired] [Range(0, 1439)] int StartMinute,
    [property: JsonRequired] [Range(1, 1440)] int EndMinute);

public record UpdateWorkingHoursRequest(Guid Version,
    [Required, MaxLength(70)] WorkingHoursInput[] Intervals);

// A combined save must never infer deactivation or an empty schedule from missing fields.
public sealed record ManageDoctorScheduleRequest
{
    public required Guid Version { get; init; }
    [Required] public required DoctorDetails Profile { get; init; }
    public required bool IsPublished { get; init; }
    public required bool IsActive { get; init; }
    [Required, MaxLength(70)] public required WorkingHoursInput[] Intervals { get; init; }
}

public record DoctorResponse(int Id, string FullName, string Specialty,
    int PracticeStartYear, string? Biography, string? PhotoPath,
    bool IsPublished, bool IsActive, Guid Version, WorkingHoursInput[] WorkingHours);
// Only the fields required to select an already-authorized Doctor account.
public record EligibleDoctorUserResponse(int UserId, string FullName);
