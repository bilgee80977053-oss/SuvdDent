using System.Collections.Concurrent;
using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.RegularExpressions;
using DentalApi.Contracts;
using DentalApi.Data;
using DentalApi.Models;
using DentalApi.Services;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;
using Npgsql;
using Xunit;

namespace DentalApi.IntegrationTests;

[AttributeUsage(AttributeTargets.Method)]
public sealed class CloudPgFixtureFactAttribute : FactAttribute
{
    public CloudPgFixtureFactAttribute()
    {
        if (Environment.GetEnvironmentVariable("SUVDDENT_CLOUD_CI_PG") != "1")
            Skip = "Opt-in requires a disposable fixture service on 127.0.0.1:15439.";
    }
}

public sealed class CloudDemoPgWorkflowTests
{
    private static readonly DateTimeOffset Now = new(2026, 11, 30, 2, 0, 0, TimeSpan.Zero);
    private const string Email = "cloud-pg-patient@example.invalid";
    private const string SyntheticPassword = "Isolated fixture password, not a credential";
    // No environment connection strings, secrets, or host overrides are accepted.
    private static readonly string ConnectionString = new NpgsqlConnectionStringBuilder
    {
        Host = "127.0.0.1", Port = 15439, Database = "suvddent_cloud_demo",
        Username = "suvddent_cloud_fixture", Password = "suvddent-fixture-test-only",
        SslMode = SslMode.Disable, Pooling = false, Timeout = 5,
        CommandTimeout = 45, SearchPath = "public", IncludeErrorDetail = false
    }.ConnectionString;

    [CloudPgFixtureFact]
    [Trait("Category", "CloudPgFixture")]
    public async Task Real_http_otp_and_booking_persist_in_the_owned_postgresql_fixture()
    {
        await RequireFreshTarget();
        using (var app = new App())
        {
            await Prepare(app, bootstrap: true);
            using var client = app.CreateTestClient();
            using var registered = await client.PostAsJsonAsync("/api/Auth/register", new
            {
                clinicId = 1, fullName = "Synthetic cloud patient", email = Email,
                password = SyntheticPassword, verificationMethod = "email"
            });
            Assert.Equal(HttpStatusCode.OK, registered.StatusCode);
            var pending = await registered.Content.ReadFromJsonAsync<JsonElement>();
            Assert.False(pending.TryGetProperty("code", out _));
            var otp = Assert.Single(app.Email.Messages);
            Assert.Equal(Email, otp.Recipient);
            Assert.Matches("^[0-9]{6}$", otp.Code);
            using var verified = await client.PostAsJsonAsync("/api/Auth/verify", new
            {
                userId = pending.GetProperty("userId").GetInt32(),
                registrationToken = pending.GetProperty("registrationToken").GetString(),
                code = otp.Code
            });
            Assert.Equal(HttpStatusCode.OK, verified.StatusCode);
            var session = await Login(client);
            Assert.Equal(pending.GetProperty("userId").GetInt32(), session.GetProperty("userId").GetInt32());
            using var profile = await client.PostAsJsonAsync("/api/Patients/me", new
            {
                fullName = "Synthetic cloud patient", phone = "00000123", address = "Offline fixture only"
            });
            Assert.Equal(HttpStatusCode.Created, profile.StatusCode);

            using var consent = await client.PutAsJsonAsync("/api/notification-preferences/me",
                new { emailEnabled = true, smsEnabled = false });
            Assert.Equal(HttpStatusCode.OK, consent.StatusCode);

            var service = Assert.Single(await client.GetFromJsonAsync<BookingServiceResponse[]>("/api/appointments/services") ?? []);
            var doctor = Assert.Single(await client.GetFromJsonAsync<BookingDoctorResponse[]>(
                $"/api/appointments/doctors?serviceId={service.Id}") ?? []);
            var slots = await client.GetFromJsonAsync<AppointmentSlotsResponse>(
                $"/api/appointments/slots?doctorProfileId={doctor.Id}&serviceId={service.Id}&date=2026-12-01");
            Assert.NotNull(slots);
            Assert.NotEmpty(slots.Slots);

            using var booked = await client.PostAsJsonAsync("/api/appointments", new
            {
                doctorProfileId = doctor.Id, serviceId = service.Id,
                startUtc = slots.Slots[0].StartUtc.ToString("O"), requestId = Guid.NewGuid()
            });
            Assert.Equal(HttpStatusCode.Created, booked.StatusCode);
            var booking = await booked.Content.ReadFromJsonAsync<AppointmentResponse>();
            Assert.NotNull(booking);
            Assert.Equal("Confirmed", booking.Status);
        }

        // Close/recreate the application and DB connections; JWT and Data Protection
        // session state are intentionally not carried across this boundary.
        using (var reopened = new App())
        {
            await Prepare(reopened, bootstrap: false);
            using var client = reopened.CreateTestClient();
            await Login(client);
            var profile = await client.GetFromJsonAsync<JsonElement>("/api/Patients/me");
            Assert.Equal("00000123", profile.GetProperty("phone").GetString());
            var history = await client.GetFromJsonAsync<JsonElement>("/api/appointments/me");
            Assert.Equal("Confirmed", Assert.Single(history.GetProperty("items").EnumerateArray())
                .GetProperty("status").GetString());

            using var scope = reopened.Services.CreateScope();
            var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
            var account = await db.Users.AsNoTracking().SingleAsync(x => x.ClinicId == 1 && x.Email == Email);
            Assert.True(account.IsActive);
            Assert.True(account.IsEmailVerified);
            var row = await db.Set<NotificationOutbox>().AsNoTracking().SingleAsync();
            Assert.Equal(Email, row.Recipient);
            Assert.Equal(NotificationChannel.Email, row.Channel);
            Assert.Equal(NotificationEvent.Confirmed, row.Event);
            Assert.Equal(NotificationState.Pending, row.State);
            Assert.Empty(reopened.Email.Messages);
        }
        // Deliberately no dropping/schema cleanup. The CI service is disposable.
    }

    private static async Task<JsonElement> Login(HttpClient client)
    {
        using var response = await client.PostAsJsonAsync("/api/Auth/login",
            new { clinicId = 1, identifier = Email, password = SyntheticPassword });
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var result = await response.Content.ReadFromJsonAsync<JsonElement>();
        client.DefaultRequestHeaders.Authorization =
            new AuthenticationHeaderValue("Bearer", result.GetProperty("token").GetString());
        return result;
    }

    private static async Task RequireFreshTarget()
    {
        await using var connection = new NpgsqlConnection(ConnectionString);
        await connection.OpenAsync();
        await using var command = connection.CreateCommand();
        command.CommandText = """
            SELECT current_database() = 'suvddent_cloud_demo'
                AND current_user = 'suvddent_cloud_fixture'
                AND NOT EXISTS (
                  SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
                   WHERE n.nspname NOT IN ('pg_catalog', 'information_schema')
                     AND n.nspname !~ '^pg_'
                )
            """;
        Assert.True(await command.ExecuteScalarAsync() is true,
            "Refusing a nonempty or unrecognized disposable PostgreSQL fixture.");
    }

    private static async Task Prepare(App app, bool bootstrap)
    {
        using var scope = app.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        Assert.IsType<PostgreSqlAppDbContext>(db);
        Assert.Equal(ConnectionString, db.Database.GetConnectionString());
        await CloudDemoHost.PrepareDatabaseAsync(db, new ConfigurationBuilder().Build(),
            new CloudDemoOptions(15439, ConnectionString, bootstrap, Email));
    }

    private sealed class App : WebApplicationFactory<Program>
    {
        internal CaptureEmail Email { get; } = new();

        protected override void ConfigureWebHost(IWebHostBuilder builder)
        {
            builder.UseEnvironment("Testing").ConfigureAppConfiguration((_, configuration) =>
            {
                configuration.Sources.Clear();
                configuration.AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["Database:Provider"] = "Sqlite", ["ConnectionStrings:Default"] = "Data Source=:memory:",
                    ["AllowedHosts"] = "localhost",
                    ["Notifications:WorkerEnabled"] = "false", ["Notifications:Sms:Enabled"] = "false",
                    ["Jwt:Key"] = "Synthetic cloud fixture only JWT patient signing material",
                    ["Jwt:Issuer"] = "CloudPgFixturePatientIssuer", ["Jwt:Audience"] = "CloudPgFixturePatients",
                    ["Jwt:ExpireHours"] = "1",
                    ["PlatformJwt:Key"] = "Separate synthetic cloud fixture platform signing material",
                    ["PlatformJwt:Issuer"] = "CloudPgFixturePlatformIssuer", ["PlatformJwt:Audience"] = "CloudPgFixturePlatform"
                });
            }).ConfigureServices(services =>
            {
                // Replace only the Testing host's bootstrap registrations. The real
                // API then uses the provider-specific PostgreSQL context for all routes.
                services.RemoveAll<AppDbContext>();
                services.RemoveAll<DbContextOptions<AppDbContext>>();
                services.RemoveAll<IDbContextOptionsConfiguration<AppDbContext>>();
                services.AddDbContext<AppDbContext, PostgreSqlAppDbContext>(options => options.UseNpgsql(ConnectionString));
                services.RemoveAll<EmailService>();
                services.AddSingleton<EmailService>(Email);
                services.RemoveAll<TimeProvider>();
                services.AddSingleton<TimeProvider>(new FixedClock());
            });
        }

        internal HttpClient CreateTestClient() => CreateClient(new WebApplicationFactoryClientOptions
        {
            BaseAddress = new Uri("https://localhost"), AllowAutoRedirect = false
        });
    }

    private sealed class FixedClock : TimeProvider
    {
        public override DateTimeOffset GetUtcNow() => Now;
    }

    private sealed class CaptureEmail() : EmailService(new ConfigurationBuilder().Build())
    {
        internal ConcurrentQueue<(string Recipient, string Code)> Messages { get; } = new();
        public override bool IsAvailable => true;

        public override Task SendAsync(string toEmail, string subject, string body,
            string? messageId = null, CancellationToken cancellationToken = default)
        {
            cancellationToken.ThrowIfCancellationRequested();
            Assert.Equal(Email, toEmail);
            var code = Regex.Match(body, "Таны баталгаажуулах код: ([0-9]{6})").Groups[1].Value;
            Assert.Matches("^[0-9]{6}$", code);
            Messages.Enqueue((toEmail, code));
            return Task.CompletedTask;
        }

        public override Task SendAlternativeAsync(string toEmail, string subject, string text, string html,
            string messageId, CancellationToken cancellationToken) =>
            throw new InvalidOperationException("The disposable fixture sends no notification mail.");
    }
}
