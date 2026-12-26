using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using DentalApi.Contracts;
using DentalApi.Data;
using DentalApi.Models;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Xunit;

namespace DentalApi.IntegrationTests;

public sealed class StaffInvitationTests
{
    private static readonly InviteDoctorRequest Invite =
        new("Invited Doctor", "invited-doctor@example.invalid");

    [Fact]
    public async Task Staff_directory_exposes_only_own_clinic_doctors_and_the_allowed_fields()
    {
        const string path = "/api/admin/staff/doctors";
        using var app = new DoctorApiFactory();
        await app.SeedAsync();

        using var anonymous = app.Client();
        using var unauthorized = await anonymous.GetAsync(path);
        Assert.Equal(HttpStatusCode.Unauthorized, unauthorized.StatusCode);
        using var nurse = await app.AsAsync(16);
        using var nurseResponse = await nurse.GetAsync(path);
        Assert.Equal(HttpStatusCode.Forbidden, nurseResponse.StatusCode);

        using var directorA = await app.AsAsync(15);
        using var directorB = await app.AsAsync(25, 202);
        await AssertDirectoryAsync(directorA, [13, 17, 18, 19, 20, 21]);
        await AssertDirectoryAsync(directorB, [23]);
        await AssertDirectoryAsync(directorA, [13, 17, 19, 20], "?isActive=true");
        await AssertDirectoryAsync(directorA, [18, 21], "?isActive=false");
        await AssertDirectoryAsync(directorB, [], "?isActive=false");
        Assert.Equal(0, app.InvitationSender.Count);

        async Task AssertDirectoryAsync(HttpClient client, int[] expectedUserIds, string query = "")
        {
            using var response = await client.GetAsync(path + query);
            Assert.Equal(HttpStatusCode.OK, response.StatusCode);
            Assert.True(response.Headers.CacheControl?.NoStore);

            var rows = (await response.Content.ReadFromJsonAsync<JsonElement>()).EnumerateArray().ToArray();
            Assert.Equal(expectedUserIds, rows.Select(row => row.GetProperty("userId").GetInt32()).Order());
            foreach (var row in rows)
            {
                Assert.Equal(
                    new[] { "email", "fullName", "isActive", "isEmailVerified", "role", "userId" },
                    row.EnumerateObject().Select(field => field.Name).Order(StringComparer.Ordinal));
                Assert.Equal("Doctor", row.GetProperty("role").GetString());
            }
        }
    }

    [Fact]
    public async Task Disabling_a_director_revokes_the_existing_session_without_affecting_the_other_clinic()
    {
        const string path = "/api/admin/staff/doctors";
        using var app = new DoctorApiFactory();
        await app.SeedAsync();
        using var directorA = await app.AsAsync(15);
        using var directorB = await app.AsAsync(25, 202);
        using var before = await directorA.GetAsync(path);
        Assert.Equal(HttpStatusCode.OK, before.StatusCode);

        using (var scope = app.Services.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
            (await db.Users.SingleAsync(user => user.Id == 15 && user.ClinicId == 101)).IsActive = false;
            await db.SaveChangesAsync();
        }

        using var revoked = await directorA.GetAsync(path);
        Assert.Equal(HttpStatusCode.Unauthorized, revoked.StatusCode);
        Assert.DoesNotContain("user13@example.invalid", await revoked.Content.ReadAsStringAsync());
        using var unaffected = await directorB.GetAsync(path);
        Assert.Equal(HttpStatusCode.OK, unaffected.StatusCode);
        var doctors = (await unaffected.Content.ReadFromJsonAsync<DirectorStaffResponse[]>())!;
        Assert.Equal(23, Assert.Single(doctors).UserId);
        Assert.Equal(0, app.InvitationSender.Count);
    }

    [Fact]
    public async Task Director_invites_only_inactive_doctor_without_exposing_code()
    {
        using var app = new DoctorApiFactory();
        await app.SeedAsync();
        var beforeB = await app.SnapshotAsync(202);
        using var director = await app.AsAsync(15);
        using var response = await director.PostAsJsonAsync(
            "/api/admin/staff/invite-doctor?clinicId=202&role=Director", Invite);
        Assert.Equal(HttpStatusCode.Accepted, response.StatusCode);
        var body = await response.Content.ReadAsStringAsync();
        Assert.DoesNotContain("code", body, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("password", body, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("Invited Doctor", body, StringComparison.OrdinalIgnoreCase);
        var mail = app.InvitationSender.Latest();
        Assert.Equal("invited-doctor@example.invalid", mail.Email);
        Assert.Matches("^[0-9]{8}$", mail.Code);
        Assert.Equal("Clinic A", mail.Clinic);

        using var scope = app.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var staff = await db.Users.AsNoTracking().SingleAsync(
            u => u.ClinicId == 101 && u.Email == Invite.Email);
        Assert.Equal(Role.Doctor, staff.Role);
        Assert.False(staff.IsActive);
        Assert.False(staff.IsEmailVerified);
        Assert.DoesNotContain(mail.Code, staff.PasswordHash);
        Assert.Equal(beforeB, await app.SnapshotAsync(202));
        using var login = await director.PostAsJsonAsync("/api/Auth/login", new {
            identifier = Invite.Email, password = "Guess-unused-credentials", clinicId = 101
        });
        Assert.Equal(HttpStatusCode.Unauthorized, login.StatusCode);
    }

    private static string StatusPath(int id) => $"/api/admin/staff/doctors/{id}/invitation-status";

    private static async Task AssertPendingAsync(HttpClient director, int id, bool expected)
    {
        using var response = await director.GetAsync(StatusPath(id));
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.True(response.Headers.CacheControl?.NoStore);
        using var json = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
        var field = Assert.Single(json.RootElement.EnumerateObject());
        Assert.Equal("isPending", field.Name);
        Assert.Equal(expected, field.Value.GetBoolean());
    }

    [Fact]
    public async Task Invitee_accepts_once_and_sets_own_password()
    {
        using var app = new DoctorApiFactory();
        await app.SeedAsync();
        using var director = await app.AsAsync(15);
        using var invited = await director.PostAsJsonAsync(
            "/api/admin/staff/invite-doctor", Invite);
        Assert.Equal(HttpStatusCode.Accepted, invited.StatusCode);
        const string directory = "/api/admin/staff/doctors?isActive=";
        var inactive = await director.GetFromJsonAsync<DirectorStaffResponse[]>(directory + "false");
        var pending = Assert.Single(inactive!, row => row.Email == Invite.Email);
        Assert.False(pending.IsActive);
        Assert.False(pending.IsEmailVerified);
        await AssertPendingAsync(director, pending.UserId, true);
        using var otherDirector = await app.AsAsync(25, 202);
        using var nurse = await app.AsAsync(16);
        using var foreign = await otherDirector.GetAsync(StatusPath(pending.UserId));
        using var nonDoctor = await director.GetAsync(StatusPath(11));
        using var denied = await nurse.GetAsync(StatusPath(pending.UserId));
        Assert.Equal(HttpStatusCode.NotFound, foreign.StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, nonDoctor.StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, denied.StatusCode);
        var code = app.InvitationSender.Latest().Code;
        using var publicClient = app.Client();
        var request = new AcceptDoctorInvitationRequest(
            101, Invite.Email, code, "A-unique-secret-password-123!");
        using var accepted = await publicClient.PostAsJsonAsync(
            "/api/staff-invitations/accept", request);
        Assert.Equal(HttpStatusCode.OK, accepted.StatusCode);
        var active = await director.GetFromJsonAsync<DirectorStaffResponse[]>(directory + "true");
        var activated = Assert.Single(active!, row => row.UserId == pending.UserId);
        Assert.True(activated.IsActive && activated.IsEmailVerified);
        await AssertPendingAsync(director, activated.UserId, false);
        var remaining = await director.GetFromJsonAsync<DirectorStaffResponse[]>(directory + "false");
        Assert.DoesNotContain(remaining!, row => row.UserId == pending.UserId);
        Assert.Equal(1, app.InvitationSender.Count);
        using var replay = await publicClient.PostAsJsonAsync(
            "/api/staff-invitations/accept", request);
        Assert.Equal(HttpStatusCode.BadRequest, replay.StatusCode);
        using var wrongClinic = await publicClient.PostAsJsonAsync(
            "/api/staff-invitations/accept",
            request with { ClinicId = 202 });
        Assert.Equal(HttpStatusCode.BadRequest, wrongClinic.StatusCode);

        using var login = await publicClient.PostAsJsonAsync("/api/Auth/login", new {
            identifier = Invite.Email, password = request.NewPassword, clinicId = 101
        });
        Assert.Equal(HttpStatusCode.OK, login.StatusCode);
        var session = (await login.Content.ReadFromJsonAsync<JsonElement>());
        Assert.Equal("Doctor", session.GetProperty("role").GetString());

        using var eligible = await director.GetAsync("/api/admin/Doctors/eligible-users");
        Assert.Equal(HttpStatusCode.OK, eligible.StatusCode);
        var rows = (await eligible.Content.ReadFromJsonAsync<EligibleDoctorUserResponse[]>())!;
        Assert.Contains(rows, row => row.FullName == Invite.FullName);
    }

    [Theory]
    [InlineData(11, 101)]
    [InlineData(13, 101)]
    [InlineData(25, 202)]
    public async Task Only_Director_can_invite_to_own_clinic(int callerId, int callerClinic)
    {
        using var app = new DoctorApiFactory();
        await app.SeedAsync();
        using var client = await app.AsAsync(callerId, callerClinic);
        using var response = await client.PostAsJsonAsync(
            "/api/admin/staff/invite-doctor", Invite);
        if (callerId == 25)
        {
            Assert.Equal(HttpStatusCode.Accepted, response.StatusCode);
            using var scope = app.Services.CreateScope();
            var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
            Assert.False(await db.Users.AnyAsync(u =>
                u.ClinicId == 101 && u.Email == Invite.Email));
            Assert.True(await db.Users.AnyAsync(u =>
                u.ClinicId == 202 && u.Email == Invite.Email));
        }
        else
        {
            Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
            Assert.Equal(0, app.InvitationSender.Count);
        }
    }

    [Fact]
    public async Task Existing_patient_is_never_promoted_by_invitation()
    {
        using var app = new DoctorApiFactory();
        await app.SeedAsync();
        using var director = await app.AsAsync(15);
        using var response = await director.PostAsJsonAsync(
            "/api/admin/staff/invite-doctor",
            new InviteDoctorRequest("Synthetic user 11", "user11@example.invalid"));
        Assert.Equal(HttpStatusCode.Conflict, response.StatusCode);
        Assert.Equal(0, app.InvitationSender.Count);
        using var scope = app.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        Assert.Equal(Role.Patient, (await db.Users.FindAsync(11))!.Role);
    }

    [Fact]
    public async Task Invalid_codes_are_limited_and_cannot_activate_invited_account()
    {
        using var app = new DoctorApiFactory();
        await app.SeedAsync();
        using var director = await app.AsAsync(15);
        using var invited = await director.PostAsJsonAsync(
            "/api/admin/staff/invite-doctor", Invite);
        Assert.Equal(HttpStatusCode.Accepted, invited.StatusCode);
        using var client = app.Client();
        for (var i = 0; i < 5; i++)
        {
            using var bad = await client.PostAsJsonAsync("/api/staff-invitations/accept",
                new AcceptDoctorInvitationRequest(
                    101, Invite.Email, "99999999", "Test-password-strong-123"));
            Assert.Equal(HttpStatusCode.BadRequest, bad.StatusCode);
        }
        using var correct = await client.PostAsJsonAsync("/api/staff-invitations/accept",
            new AcceptDoctorInvitationRequest(
                101, Invite.Email, app.InvitationSender.Latest().Code,
                "Test-password-strong-123"));
        Assert.Equal(HttpStatusCode.BadRequest, correct.StatusCode);
        using var scope = app.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        await AssertPendingAsync(director, await db.Users.Where(u => u.Email == Invite.Email)
            .Select(u => u.Id).SingleAsync(), false);
        Assert.False((await db.Users.SingleAsync(u => u.Email == Invite.Email)).IsActive);
    }

    [Fact]
    public async Task Expired_code_cannot_activate_and_staff_list_is_Director_only()
    {
        using var app = new DoctorApiFactory();
        await app.SeedAsync();
        using var director = await app.AsAsync(15);
        using var invited = await director.PostAsJsonAsync(
            "/api/admin/staff/invite-doctor", Invite);
        Assert.Equal(HttpStatusCode.Accepted, invited.StatusCode);
        using (var scope = app.Services.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
            var userId = await db.Users.Where(u => u.Email == Invite.Email)
                .Select(u => u.Id).SingleAsync();
            var expiredAt = DateTime.UtcNow.AddMinutes(-1);
            await db.VerificationCodes.Where(c => c.UserId == userId &&
                c.Purpose == "doctor-invite")
                .ExecuteUpdateAsync(s => s.SetProperty(
                    c => c.ExpiresAt, expiredAt));
        }
        using var client = app.Client();
        using var response = await client.PostAsJsonAsync(
            "/api/staff-invitations/accept",
            new AcceptDoctorInvitationRequest(
                101, Invite.Email, app.InvitationSender.Latest().Code,
                "Test-password-strong-123"));
        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
        using var patient = await app.AsAsync(11);
        using var forbidden = await patient.GetAsync("/api/admin/staff/doctors");
        Assert.Equal(HttpStatusCode.Forbidden, forbidden.StatusCode);
        using var list = await director.GetAsync("/api/admin/staff/doctors");
        Assert.Equal(HttpStatusCode.OK, list.StatusCode);
        var json = await list.Content.ReadAsStringAsync();
        Assert.DoesNotContain("password", json, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("codeHash", json, StringComparison.OrdinalIgnoreCase);
        Assert.Contains(Invite.Email, json);
        var doctors = JsonSerializer.Deserialize<DirectorStaffResponse[]>(json, JsonSerializerOptions.Web);
        await AssertPendingAsync(director, Assert.Single(doctors!, u => u.Email == Invite.Email).UserId, false);
    }
}
