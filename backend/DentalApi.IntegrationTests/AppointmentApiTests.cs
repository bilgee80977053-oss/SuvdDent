using System.Collections.Concurrent;
using System.Data.Common;
using System.Diagnostics;
using System.Globalization;
using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using DentalApi.Contracts;
using DentalApi.Controllers;
using DentalApi.Data;
using DentalApi.Models;
using DentalApi.Services;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Hosting.Server;
using Microsoft.AspNetCore.Hosting.Server.Features;
using Microsoft.Data.Sqlite;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Diagnostics;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;
using Microsoft.OpenApi;
using Npgsql;
using Swashbuckle.AspNetCore.Swagger;
using Xunit;

namespace DentalApi.IntegrationTests;

public sealed class AppointmentApiTests
{
    private const string Url = "/api/appointments";
    private sealed class Clock : TimeProvider
    {
        internal DateTimeOffset Now = new(2026, 11, 1, 0, 0, 0, TimeSpan.Zero);
        public override DateTimeOffset GetUtcNow() => Now;
    }
    private sealed class FailCommit : DbTransactionInterceptor
    {
        internal bool Enabled;
        internal Exception Error = new SqliteException("synthetic-private-commit-failure", 5);
        public override ValueTask<InterceptionResult> TransactionCommittingAsync(DbTransaction transaction,
            TransactionEventData eventData, InterceptionResult result, CancellationToken cancellationToken = default)
        {
            if (Enabled) throw Error;
            return ValueTask.FromResult(result);
        }
    }
    private sealed class Factory(bool loopback = false) : DoctorApiFactory
    {
        internal readonly FailCommit Failure = new();
        internal readonly Clock Time = new();
        internal readonly FakeNotificationEmailSender Mail = new();
        internal readonly FakeSmsSender Sms = new();
        protected override void ConfigureWebHost(IWebHostBuilder builder)
        {
            base.ConfigureWebHost(builder);
            if (loopback)
                builder.ConfigureAppConfiguration((_, configuration) =>
                    configuration.AddInMemoryCollection(new Dictionary<string, string?>
                    {
                        ["AllowedHosts"] = "127.0.0.1",
                        ["Notifications:WorkerEnabled"] = "false"
                    }));
            builder.ConfigureServices(services =>
            {
                services.RemoveAll<TimeProvider>(); services.AddSingleton<TimeProvider>(Time);
                services.RemoveAll<INotificationEmailSender>(); services.AddSingleton<INotificationEmailSender>(Mail);
                services.RemoveAll<ISmsSender>(); services.AddSingleton<ISmsSender>(Sms);
                services.AddDbContext<AppDbContext>(o => o.AddInterceptors(Failure));
            });
        }
    }
    [Fact]
    public void Booking_mutations_publish_the_success_statuses_and_appointment_json_schema()
    {
        using var app = new Factory();
        using var scope = app.Services.CreateScope();
        var document = scope.ServiceProvider.GetRequiredService<ISwaggerProvider>().GetSwagger("v1");

        AssertSuccess(Url, "200", "201");
        AssertSuccess($"{Url}/{{id}}/reschedule", "200");
        AssertSuccess($"{Url}/{{id}}/cancel", "200");

        void AssertSuccess(string path, params string[] expected)
        {
            var responses = document.Paths[path].Operations![HttpMethod.Post].Responses!;
            Assert.Equal(expected, responses.Keys.Where(code => code.StartsWith('2')).Order());
            foreach (var code in expected)
            {
                var schema = responses[code].Content!["application/json"].Schema;
                var reference = Assert.IsType<OpenApiSchemaReference>(schema);
                Assert.Equal(nameof(AppointmentResponse), reference.Reference.Id);
            }
        }
    }

    [Fact]
    public async Task Booking_mutations_publish_and_return_conflict_messages()
    {
        using var app = await App();
        using var scope = app.Services.CreateScope();
        var document = scope.ServiceProvider.GetRequiredService<ISwaggerProvider>().GetSwagger("v1");
        foreach (var path in new[] { Url, $"{Url}/{{id}}/reschedule", $"{Url}/{{id}}/cancel" })
        {
            var conflict = document.Paths[path].Operations![HttpMethod.Post].Responses!["409"];
            var schema = Assert.IsType<OpenApiSchemaReference>(conflict.Content!["application/json"].Schema);
            Assert.Equal(nameof(AppointmentConflictResponse), schema.Reference.Id);
        }
        var shape = document.Components!.Schemas![nameof(AppointmentConflictResponse)];
        Assert.Contains("message", shape.Required!);
        Assert.Equal(JsonSchemaType.String, shape.Properties!["message"].Type);

        using var client = await app.AsAsync(11);
        var request = Request();
        var booked = await Book(client, request);
        await AssertConflict(await client.PostAsJsonAsync(Url, request with { StartUtc = "2026-11-02T10:00:00+08:00" }));
        await AssertConflict(await client.PostAsJsonAsync(MoveUrl(booked.Id), MoveRequest(booked.StartUtc)));
        app.Time.Now = booked.StartUtc;
        await AssertConflict(await client.PostAsync($"{Url}/{booked.Id}/cancel", null));

        static async Task AssertConflict(HttpResponseMessage response)
        {
            using (response)
            {
                Assert.Equal(HttpStatusCode.Conflict, response.StatusCode);
                Assert.Equal("application/json", response.Content.Headers.ContentType?.MediaType);
                var body = await response.Content.ReadFromJsonAsync<JsonElement>();
                Assert.False(string.IsNullOrWhiteSpace(body.GetProperty("message").GetString()));
            }
        }
    }

    private static async Task Mutate(Factory app, Func<AppDbContext, Task> action)
    {
        using var scope = app.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        await action(db);
    }
    private static async Task<Factory> App(bool loopback = false)
    {
        var app = new Factory(loopback);
        if (loopback)
            app.UseKestrel(0);  // WebApplicationFactory binds 127.0.0.1 on an ephemeral port.
        await app.SeedAsync();
        await Mutate(app, async db =>
        {
            var user = await db.Users.SingleAsync(u => u.Id == 11 && u.ClinicId == 101);
            user.IsPhoneVerified = true;
            db.Add(new NotificationPreference { ClinicId = 101, UserId = 11, EmailEnabled = true, SmsEnabled = true });
            var clinic = await db.Clinics.SingleAsync(c => c.Id == 101);
            clinic.CountryCode = "MN"; clinic.ProvinceOrCapitalCode = "11"; clinic.SoumOrDistrictCode = "1101";
            clinic.AddressLine = "Synthetic address"; clinic.TimeZoneId = "Asia/Ulaanbaatar";
            clinic.TimeZoneStatus = TimeZoneStatus.Verified; clinic.TimeZoneVerifiedAtUtc = DateTime.UtcNow;
            clinic.TimeZoneVerifiedByUserId = 15; clinic.TimeZoneVerifiedClinicId = 101;
            db.Users.Add(new User { Id = 28, ClinicId = 101, Role = Role.Accountant, FullName = "Synthetic accountant",
                Email = "user28@example.invalid", PasswordHash = user.PasswordHash, IsEmailVerified = true });
            db.Users.Add(new User { Id = 27, ClinicId = 101, Role = Role.Patient, FullName = "Synthetic second patient",
                Email = "user27@example.invalid", PasswordHash = BCrypt.Net.BCrypt.HashPassword(DentalApiFactory.Password, workFactor: 4), IsEmailVerified = true });
            db.Patients.Add(new Patient { Id = 43, ClinicId = 101, UserId = 27, FullName = "Synthetic second patient" });
            db.Services.AddRange(new Service { Id = 51, ClinicId = 101, Name = "Synthetic treatment", MinPrice = 100 },
                new Service { Id = 52, ClinicId = 101, Name = "Inactive", IsActive = false },
                new Service { Id = 61, ClinicId = 202, Name = "Other clinic" });
            db.DoctorProfiles.Add(new DoctorProfile { Id = 36, ClinicId = 101, UserId = 20, IsPublished = true });
            await db.SaveChangesAsync();
            foreach (var doctor in new[] { 31, 33, 34, 35, 36 })
            {
                db.DoctorServices.Add(new DoctorService { ClinicId = 101, DoctorProfileId = doctor, ServiceId = 51,
                    DurationMinutes = 30, BufferBeforeMinutes = 5, BufferAfterMinutes = 10 });
                if (doctor != 31) db.DoctorWorkingHours.Add(new DoctorWorkingHours { ClinicId = 101, DoctorProfileId = doctor,
                    DayOfWeek = 1, StartMinute = 540, EndMinute = 780 });
            }
            await db.SaveChangesAsync();
        });
        return app;
    }
    private static CreateAppointmentRequest Request(string start = "2026-11-02T09:15:00+08:00", int doctor = 31,
        int service = 51, Guid? request = null) => new(doctor, service, start, request ?? Guid.NewGuid());
    private static async Task AssertStatus(HttpResponseMessage response, HttpStatusCode status)
    {
        using (response)
        {
            Assert.True(response.StatusCode == status, $"Expected {status}; actual {response.StatusCode}: {await response.Content.ReadAsStringAsync()}");
        }
    }
    [Theory]
    [InlineData("")]
    [InlineData("invalid")]
    public async Task Invalid_booking_and_move_share_message_and_preserve_original(string start)
    {
        using var app = await App();
        using var client = await app.AsAsync(11);
        var original = await Book(client);
        using var create = await client.PostAsJsonAsync(Url, Request(start));
        using var move = await client.PostAsJsonAsync(MoveUrl(original.Id),
            new RescheduleAppointmentRequest(start, Guid.NewGuid()));
        using var scope = app.Services.CreateScope();
        var document = scope.ServiceProvider.GetRequiredService<ISwaggerProvider>().GetSwagger("v1");
        foreach (var (path, response) in new[] { (Url, create), ($"{Url}/{{id}}/reschedule", move) })
        {
            Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
            var body = await response.Content.ReadFromJsonAsync<JsonElement>();
            Assert.Equal("Захиалгын мэдээлэл буруу байна.", body.GetProperty("message").GetString());
            var mediaType = start.Length == 0 ? "application/problem+json" : "application/json";
            Assert.Equal(mediaType, response.Content.Headers.ContentType?.MediaType);
            var content = document.Paths[path].Operations![HttpMethod.Post].Responses!["400"].Content!;
            var reference = Assert.IsType<OpenApiSchemaReference>(content[mediaType].Schema);
            var schema = document.Components!.Schemas![reference.Reference.Id!];
            Assert.Contains("message", schema.Required!);
            Assert.Equal(JsonSchemaType.String, schema.Properties!["message"].Type);
            Assert.Equal(start.Length == 0, schema.Properties.ContainsKey("errors"));
            Assert.Equal(start.Length == 0, body.TryGetProperty("errors", out _));
            if (start.Length == 0)
            {
                Assert.Contains("status", schema.Properties.Keys);
                Assert.Equal(400, body.GetProperty("status").GetInt32());
                Assert.NotEmpty(body.GetProperty("errors").EnumerateObject());
            }
        }
        Assert.Equal(1, await Count(app));
        var current = await client.GetFromJsonAsync<AppointmentResponse>($"{Url}/{original.Id}");
        Assert.Equal(original, current);
    }

    [Fact]
    public async Task Invalid_cancel_id_returns_localized_message()
    {
        using var app = await App();
        using var client = await app.AsAsync(11);
        using var response = await client.PostAsync($"{Url}/0/cancel", null);
        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
        var body = await response.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal("Захиалгын дугаар буруу байна.", body.GetProperty("message").GetString());
    }

    private static async Task<AppointmentResponse> Book(HttpClient client, CreateAppointmentRequest? request = null)
    {
        using var result = await client.PostAsJsonAsync(Url, request ?? Request());
        Assert.Equal(HttpStatusCode.Created, result.StatusCode);
        Assert.NotNull(result.Headers.Location);
        return (await result.Content.ReadFromJsonAsync<AppointmentResponse>())!;
    }
    private static void AssertPatientReadSchema<T>(IServiceProvider services, string path, JsonElement body)
    {
        using var scope = services.CreateScope();
        var document = scope.ServiceProvider.GetRequiredService<ISwaggerProvider>().GetSwagger("v1");
        var ok = document.Paths[path].Operations![HttpMethod.Get].Responses!["200"];
        var schema = Assert.IsType<OpenApiSchemaReference>(ok.Content!["application/json"].Schema);
        Assert.Equal(typeof(T).Name, schema.Reference.Id);
        var fields = document.Components!.Schemas![typeof(T).Name].Properties!.Keys;
        Assert.Equal(fields.Order(StringComparer.Ordinal),
            body.EnumerateObject().Select(p => p.Name).Order(StringComparer.Ordinal));
    }

    private const string NoticesUrl = "/api/appointment-notifications/me";

    private static Appointment NoticeFixture(int clinic, int patient, int doctor, int service,
        DateTimeOffset start, Guid request, AppointmentStatus status = AppointmentStatus.Confirmed) => new()
    {
        ClinicId = clinic, PatientId = patient, DoctorProfileId = doctor, ServiceId = service,
        StartUtc = start, EndUtc = start.AddMinutes(30),
        OccupiedStartUtc = start, OccupiedEndUtc = start.AddMinutes(30),
        DurationMinutesSnapshot = 30, ClinicTimeZoneIdSnapshot = "Asia/Ulaanbaatar",
        RequestId = request, Status = status, CreatedAtUtc = start.AddDays(-1)
    };

    [Fact]
    public async Task Appointment_notices_are_private_owner_scoped_and_no_store()
    {
        using var app = await App();
        using var anonymous = app.Client();
        await AssertStatus(await anonymous.GetAsync(NoticesUrl), HttpStatusCode.Unauthorized);
        using var doctor = await app.AsAsync(13);
        await AssertStatus(await doctor.GetAsync(NoticesUrl), HttpStatusCode.Forbidden);
        using var owner = await app.AsAsync(11);
        using var otherPatient = await app.AsAsync(27);
        using var otherClinic = await app.AsAsync(12, 202);

        Assert.Empty((await otherPatient.GetFromJsonAsync<AppointmentStatusNotices>(NoticesUrl))!.Items);
        var key = Guid.NewGuid();
        var booking = await Book(owner, Request(request:key));
        var neighboringBooking = await Book(otherPatient, Request("2026-11-02T10:00:00+08:00"));
        var foreign = NoticeFixture(202, 42, 32, 61, booking.StartUtc, key);
        await Mutate(app, async db =>
        {
            db.DoctorServices.Add(new DoctorService
            {
                ClinicId = 202, DoctorProfileId = 32, ServiceId = 61, DurationMinutes = 30, IsActive = true
            });
            await db.SaveChangesAsync();
            db.Appointments.Add(foreign);
            await db.SaveChangesAsync();
        });

        using var response = await owner.GetAsync(NoticesUrl + "?clinicId=202&userId=12&patientId=42");
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.True(response.Headers.CacheControl!.NoStore);
        var json = await response.Content.ReadFromJsonAsync<JsonElement>();
        AssertPatientReadSchema<AppointmentStatusNotices>(app.Services, NoticesUrl, json);
        Assert.Equal(new[] { "items" }, json.EnumerateObject().Select(x => x.Name));
        var item = Assert.Single(json.GetProperty("items").EnumerateArray());
        Assert.Equal(new[] { "appointmentId", "appointmentStartUtc", "clinicTimeZoneId", "kind" },
            item.EnumerateObject().Select(x => x.Name).Order());
        Assert.Equal(booking.Id, item.GetProperty("appointmentId").GetInt32());
        Assert.Equal("Confirmed", item.GetProperty("kind").GetString());
        Assert.Equal(booking.StartUtc, item.GetProperty("appointmentStartUtc").GetDateTimeOffset());
        Assert.Equal(TimeSpan.Zero, item.GetProperty("appointmentStartUtc").GetDateTimeOffset().Offset);
        Assert.Equal("Asia/Ulaanbaatar", item.GetProperty("clinicTimeZoneId").GetString());
        Assert.Equal(neighboringBooking.Id, Assert.Single(
            (await otherPatient.GetFromJsonAsync<AppointmentStatusNotices>(NoticesUrl))!.Items).AppointmentId);
        Assert.Equal(foreign.Id, Assert.Single(
            (await otherClinic.GetFromJsonAsync<AppointmentStatusNotices>(NoticesUrl))!.Items).AppointmentId);
        await Mutate(app, async db =>
        {
            (await db.Patients.FindAsync(41))!.IsActive = false;
            await db.SaveChangesAsync();
        });
        Assert.Empty((await owner.GetFromJsonAsync<AppointmentStatusNotices>(NoticesUrl))!.Items);
    }

    [Fact]
    public async Task Appointment_notices_show_only_the_current_move_or_cancellation_not_delivery()
    {
        using var app = await App();
        using var owner = await app.AsAsync(11);
        var original = await Book(owner);
        using var move = await owner.PostAsJsonAsync(MoveUrl(original.Id),
            new RescheduleAppointmentRequest("2026-11-02T09:30:00+08:00", Guid.NewGuid()));
        Assert.Equal(HttpStatusCode.OK, move.StatusCode);
        var replacement = (await move.Content.ReadFromJsonAsync<AppointmentResponse>())!;
        var notice = Assert.Single((await owner.GetFromJsonAsync<AppointmentStatusNotices>(NoticesUrl))!.Items);
        Assert.Equal(replacement.Id, notice.AppointmentId);
        Assert.Equal("Rescheduled", notice.Kind);
        Assert.Equal(replacement.StartUtc, notice.AppointmentStartUtc);
        await AssertStatus(await owner.PostAsync($"{Url}/{replacement.Id}/cancel", null), HttpStatusCode.OK);
        var cancelled = Assert.Single((await owner.GetFromJsonAsync<AppointmentStatusNotices>(NoticesUrl))!.Items);
        Assert.Equal(replacement.Id, cancelled.AppointmentId);
        Assert.Equal("Cancelled", cancelled.Kind);
        Assert.Equal(replacement.StartUtc, cancelled.AppointmentStartUtc);
        Assert.Empty(app.Mail.Sent);
        Assert.Empty(app.Sms.Sent);
    }

    [Fact]
    public async Task Appointment_notices_are_capped_at_thirty_in_deterministic_latest_date_order()
    {
        using var app = await App();
        using var owner = await app.AsAsync(11);
        var start = new DateTimeOffset(2026, 11, 2, 1, 15, 0, TimeSpan.Zero);
        var records = Enumerable.Range(0, 35).Select(i => NoticeFixture(101, 41, 31, 51,
            start.AddDays(i % 2), Guid.NewGuid(), AppointmentStatus.Cancelled)).ToArray();
        await Mutate(app, async db => { db.Appointments.AddRange(records); await db.SaveChangesAsync(); });
        var reply = await owner.GetFromJsonAsync<AppointmentStatusNotices>(NoticesUrl);
        Assert.Equal(records.OrderByDescending(a => a.StartUtc).ThenByDescending(a => a.Id).Take(30).Select(a => a.Id),
            reply!.Items.Select(item => item.AppointmentId));
        Assert.All(reply.Items, item => Assert.Equal("Cancelled", item.Kind));
    }

    private static async Task<int> Count(Factory app)
    {
        using var scope = app.Services.CreateScope();
        return await scope.ServiceProvider.GetRequiredService<AppDbContext>().Appointments.CountAsync();
    }

    [AttributeUsage(AttributeTargets.Method)]
    private sealed class FlutterLoopbackFactAttribute : FactAttribute
    {
        public FlutterLoopbackFactAttribute()
        {
            if (Environment.GetEnvironmentVariable("SUVDDENT_E2E_FLUTTER") is null)
                Skip = "Set SUVDDENT_E2E_FLUTTER to an absolute Flutter executable path to opt in.";
        }
    }

    [FlutterLoopbackFact]
    [Trait("Category", "FlutterLoopback")]
    public async Task Flutter_reschedule_widget_over_real_loopback_preserves_original_on_conflict_and_replays()
    {
        Assert.Null(Environment.GetEnvironmentVariable("NEXORA_PG_TEST_CONNECTION"));
        Assert.Null(Environment.GetEnvironmentVariable("PGPASSWORD"));
        var flutter = Environment.GetEnvironmentVariable("SUVDDENT_E2E_FLUTTER")!;
        Assert.True(Path.IsPathFullyQualified(flutter) && File.Exists(flutter),
            "SUVDDENT_E2E_FLUTTER must identify your installed Flutter executable.");
        var repo = new DirectoryInfo(AppContext.BaseDirectory);
        while (repo != null && !File.Exists(Path.Combine(repo.FullName, "mobile", "pubspec.yaml")))
            repo = repo.Parent;
        Assert.NotNull(repo);

        await using var app = await App(loopback: true);
        app.Time.Now = DateTimeOffset.UtcNow;
        var localNow = TimeZoneInfo.ConvertTimeBySystemTimeZoneId(app.Time.Now, "Asia/Ulaanbaatar");
        var date = DateOnly.FromDateTime(localNow.DateTime).AddDays(1);
        await Mutate(app, async db =>
        {
            db.DoctorWorkingHours.RemoveRange(await db.DoctorWorkingHours
                .Where(hours => hours.ClinicId == 101 && hours.DoctorProfileId == 31).ToArrayAsync());
            await db.SaveChangesAsync();
            db.DoctorWorkingHours.Add(new DoctorWorkingHours
            {
                ClinicId = 101, DoctorProfileId = 31, DayOfWeek = (int)date.DayOfWeek,
                StartMinute = 540, EndMinute = 780
            });
            await db.SaveChangesAsync();
        });
        var bound = app.Services.GetRequiredService<IServer>().Features
            .Get<IServerAddressesFeature>()!.Addresses.Single();
        var listener = new Uri(bound);
        Assert.Equal("127.0.0.1", listener.Host);
        Assert.Equal("http", listener.Scheme);
        Assert.False(listener.IsDefaultPort);

        var command = new ProcessStartInfo(flutter)
        {
            WorkingDirectory = Path.Combine(repo.FullName, "mobile"),
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            UseShellExecute = false
        };
        foreach (var argument in new[] { "test", "--no-pub", "--reporter", "expanded",
            $"--dart-define=SUVDDENT_E2E_PORT={listener.Port}",
            $"--dart-define=SUVDDENT_E2E_DATE={date.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture)}",
            "test_support/atomic_reschedule_loopback_test.dart" })
            command.ArgumentList.Add(argument);
        command.Environment["FLUTTER_SUPPRESS_ANALYTICS"] = "true";
        command.Environment["CI"] = "true";
        using var child = Process.Start(command) ?? throw new InvalidOperationException("Flutter did not start.");
        try
        {
            var stdout = child.StandardOutput.ReadToEndAsync();
            var stderr = child.StandardError.ReadToEndAsync();
            using var within = new CancellationTokenSource(TimeSpan.FromMinutes(3));
            await child.WaitForExitAsync(within.Token);
            var output = await stdout;
            var errors = await stderr;
            Assert.True(child.ExitCode == 0, $"Flutter loopback test failed.\n{output}\n{errors}");
            // Do not mistake a skipped or empty child run for validation.
            Assert.Contains("All tests passed!", output);
            Assert.Contains("loopback widget confirmed the appointment lifecycle", output);
            await Mutate(app, async db =>
            {
                var appointments = await db.Appointments.AsNoTracking().ToArrayAsync();
                Assert.Equal(3, appointments.Length);
                var ledger = Assert.Single(await db.AppointmentReschedules.AsNoTracking().ToArrayAsync());
                Assert.Equal(101, ledger.ClinicId);
                Assert.NotEqual(Guid.Empty, ledger.RequestId);
                Assert.Equal(AppointmentStatus.Cancelled, Assert.Single(appointments, a => a.Id == ledger.SourceId).Status);
                Assert.Equal(AppointmentStatus.Confirmed, Assert.Single(appointments, a => a.Id == ledger.ReplacementId).Status);
            });
            var outbox = await Outbox(app);
            Assert.DoesNotContain(outbox, row => row.Event == NotificationEvent.Cancelled);
            Assert.Equal(outbox.Length, outbox.Select(row => (row.ClinicId, row.AppointmentId, row.Event, row.Channel)).Distinct().Count());
        }
        finally
        {
            if (!child.HasExited)
            {
                child.Kill(entireProcessTree: true);
                await child.WaitForExitAsync();
            }
        }
    }

    [Fact]
    public async Task Patient_estimate_is_private_uncached_and_never_a_payable_invoice()
    {
        using var app = await App();
        using var owner = await app.AsAsync(11);
        using var otherPatient = await app.AsAsync(27);
        using var foreignPatient = await app.AsAsync(12, clinicId: 202);
        var appointment = await Book(owner);
        var path = $"/api/appointments/{appointment.Id}/payment-estimate";

        using var estimate = await owner.GetAsync(path);
        Assert.Equal(HttpStatusCode.OK, estimate.StatusCode);
        Assert.True(estimate.Headers.CacheControl?.NoStore);
        var payload = await estimate.Content.ReadFromJsonAsync<JsonElement>();
        AssertPatientReadSchema<PaymentEstimatesController.EstimateResponse>(
            app.Services, $"{Url}/{{appointmentId}}/payment-estimate", payload);
        Assert.Equal(new[]
        {
            "appointmentId", "currency", "isFinalAmount", "maxPriceMnt", "minPriceMnt",
            "paymentState", "priceExplanation", "priceSource", "receiptState", "serviceId",
            "serviceName", "totalDueMnt"
        }, payload.EnumerateObject().Select(p => p.Name).Order(StringComparer.Ordinal));
        Assert.Equal(51, payload.GetProperty("serviceId").GetInt32());
        Assert.Equal("Synthetic treatment", payload.GetProperty("serviceName").GetString());
        Assert.Equal("MNT", payload.GetProperty("currency").GetString());
        Assert.Equal("ClinicServiceCatalog", payload.GetProperty("priceSource").GetString());
        Assert.False(string.IsNullOrWhiteSpace(payload.GetProperty("priceExplanation").GetString()));
        Assert.Equal(100, payload.GetProperty("maxPriceMnt").GetInt64());
        Assert.Equal(appointment.Id, payload.GetProperty("appointmentId").GetInt32());
        Assert.Equal(100, payload.GetProperty("minPriceMnt").GetInt64());
        Assert.False(payload.GetProperty("isFinalAmount").GetBoolean());
        Assert.Equal(JsonValueKind.Null, payload.GetProperty("totalDueMnt").ValueKind);
        Assert.Equal("NotTracked", payload.GetProperty("paymentState").GetString());
        Assert.Equal("NotIssued", payload.GetProperty("receiptState").GetString());

        static async Task<(string? Type, string? Title)> SafeNotFound(HttpResponseMessage response)
        {
            Assert.Equal(HttpStatusCode.NotFound, response.StatusCode);
            Assert.True(response.Headers.CacheControl?.NoStore);
            var problem = await response.Content.ReadFromJsonAsync<JsonElement>();
            Assert.All(problem.EnumerateObject(), field =>
                Assert.Contains(field.Name, new[] { "type", "title", "status", "traceId" }));
            Assert.Equal(404, problem.GetProperty("status").GetInt32());
            return (problem.GetProperty("type").GetString(), problem.GetProperty("title").GetString());
        }

        using var missing = await owner.GetAsync("/api/appointments/2147483647/payment-estimate");
        var expectedError = await SafeNotFound(missing);
        foreach (var unrelated in new[] { otherPatient, foreignPatient })
        {
            using var denied = await unrelated.GetAsync(path);
            Assert.Equal(expectedError, await SafeNotFound(denied));
            using var scoped = await unrelated.GetAsync(path + "?clinicId=101&userId=11");
            Assert.Equal(expectedError, await SafeNotFound(scoped));
        }
    }

    [Fact]
    public async Task Reschedule_slots_exclude_only_the_owned_original_and_make_no_changes()
    {
        using var app = await App();
        using var scope = app.Services.CreateScope();
        var document = scope.ServiceProvider.GetRequiredService<ISwaggerProvider>().GetSwagger("v1");
        foreach (var path in new[] { $"{Url}/slots", $"{Url}/{{id}}/reschedule-slots" })
        {
            var ok = document.Paths[path].Operations![HttpMethod.Get].Responses!["200"];
            var schema = Assert.IsType<OpenApiSchemaReference>(ok.Content!["application/json"].Schema);
            Assert.Equal(nameof(AppointmentSlotsResponse), schema.Reference.Id);
        }
        var schemas = document.Components!.Schemas!;
        var page = schemas[nameof(AppointmentSlotsResponse)].Properties!;
        Assert.Contains("date", page.Keys);
        Assert.Contains("timeZoneId", page.Keys);
        var slot = Assert.IsType<OpenApiSchemaReference>(page["slots"].Items);
        Assert.Equal(nameof(AppointmentSlot), slot.Reference.Id);
        var times = schemas[nameof(AppointmentSlot)].Properties!;
        Assert.Equal("date-time", times["startUtc"].Format);
        Assert.Equal("date-time", times["endUtc"].Format);

        using var owner = await app.AsAsync(11);
        using var other = await app.AsAsync(27);
        var original = await Book(owner);
        await Book(other, Request("2026-11-02T10:15:00+08:00"));
        await Book(owner, Request("2026-11-02T11:15:00+08:00", doctor: 36));
        var outboxBefore = (await Outbox(app)).Length;

        using var unchangedResponse = await owner.GetAsync(
            Url + "/slots?doctorProfileId=31&serviceId=51&date=2026-11-02");
        Assert.Equal(HttpStatusCode.OK, unchangedResponse.StatusCode);
        Assert.True(unchangedResponse.Headers.CacheControl?.NoStore);
        var unchanged = await unchangedResponse.Content.ReadFromJsonAsync<AppointmentSlotsResponse>();
        using var optionsResponse = await owner.GetAsync(
            $"{Url}/{original.Id}/reschedule-slots?date=2026-11-02&doctorProfileId=36&serviceId=61");
        Assert.Equal(HttpStatusCode.OK, optionsResponse.StatusCode);
        Assert.True(optionsResponse.Headers.CacheControl?.NoStore);
        var options = await optionsResponse.Content.ReadFromJsonAsync<AppointmentSlotsResponse>();
        Assert.Equal("2026-11-02", options!.Date);
        Assert.Equal("Asia/Ulaanbaatar", options.TimeZoneId);
        Assert.DoesNotContain(unchanged!.Slots, s => s.StartUtc == original.StartUtc.AddMinutes(15));
        Assert.Contains(options.Slots, s => s.StartUtc == original.StartUtc.AddMinutes(15));
        Assert.DoesNotContain(options.Slots, s => s.StartUtc == original.StartUtc); // no-op
        Assert.DoesNotContain(options.Slots, s => s.StartUtc == original.StartUtc.AddMinutes(30)); // other booking
        Assert.DoesNotContain(options.Slots, s => s.StartUtc == original.StartUtc.AddHours(2)); // patient's other doctor
        Assert.Equal(original, await owner.GetFromJsonAsync<AppointmentResponse>($"{Url}/{original.Id}"));
        Assert.Equal(3, await Count(app));
        Assert.Equal(outboxBefore, (await Outbox(app)).Length);
    }

    [Theory]
    [InlineData("me", 11, 101, HttpStatusCode.OK)]
    [InlineData("me?page=0", 11, 101, HttpStatusCode.BadRequest)]
    [InlineData("detail", 11, 101, HttpStatusCode.OK)]
    [InlineData("detail", 27, 101, HttpStatusCode.NotFound)]
    [InlineData("detail", 12, 202, HttpStatusCode.NotFound)]
    public async Task Appointment_reads_forbid_storage(
        string route, int userId, int clinicId, HttpStatusCode expected)
    {
        using var app = await App();
        using var owner = await app.AsAsync(11);
        var booking = await Book(owner);
        using var reader = await app.AsAsync(userId, clinicId);
        var path = route == "detail" ? $"{booking.Id}?clinicId=101&userId=11" : route;

        using var response = await reader.GetAsync($"{Url}/{path}");
        Assert.Equal(expected, response.StatusCode);
        Assert.True(response.Headers.CacheControl?.NoStore);
    }

    [Fact]
    public async Task Reschedule_slots_enforce_ownership_and_require_future_confirmed_appointment()
    {
        using var app = await App();
        using var owner = await app.AsAsync(11);
        using var sameClinic = await app.AsAsync(27);
        using var otherClinic = await app.AsAsync(12, 202);
        using var anonymous = app.Client();
        var original = await Book(owner);
        var route = $"{Url}/{original.Id}/reschedule-slots?date=2026-11-02";
        await AssertStatus(await anonymous.GetAsync(route), HttpStatusCode.Unauthorized);
        foreach (var client in new[] { sameClinic, otherClinic })
            await AssertStatus(await client.GetAsync(route + "&clinicId=101&userId=11"), HttpStatusCode.NotFound);
        await AssertStatus(await owner.GetAsync($"{Url}/2147483647/reschedule-slots?date=2026-11-02"), HttpStatusCode.NotFound);
        await AssertStatus(await owner.GetAsync($"{Url}/0/reschedule-slots?date=2026-11-02"), HttpStatusCode.BadRequest);
        using var invalidDate = await owner.GetAsync($"{Url}/{original.Id}/reschedule-slots?date=02-11-2026");
        Assert.Equal(HttpStatusCode.BadRequest, invalidDate.StatusCode);
        Assert.True(invalidDate.Headers.CacheControl?.NoStore);
        await AssertStatus(await owner.GetAsync($"{Url}/{original.Id}/reschedule-slots?date=2026-12-15"), HttpStatusCode.BadRequest);
        var start = app.Time.Now;
        app.Time.Now = original.StartUtc;
        await AssertStatus(await owner.GetAsync(route), HttpStatusCode.Conflict);
        app.Time.Now = start;
        await AssertStatus(await owner.PostAsync($"{Url}/{original.Id}/cancel", null), HttpStatusCode.OK);
        await AssertStatus(await owner.GetAsync(route), HttpStatusCode.Conflict);
    }

    private static string MoveUrl(int id) => $"{Url}/{id}/reschedule";
    private static RescheduleAppointmentRequest MoveRequest(DateTimeOffset start) => new(start.ToString("O"), Guid.NewGuid());

    [Fact]
    public async Task Reschedule_HTTP_is_scoped_to_authenticated_owner_and_validates_eligibility()
    {
        using var app = await App();
        using var owner = await app.AsAsync(11);
        using var anonymous = app.Client();
        using var doctor = await app.AsAsync(13);
        using var sameClinic = await app.AsAsync(27);
        using var otherClinic = await app.AsAsync(12, 202);
        var original = await Book(owner);
        var route = MoveUrl(original.Id);
        var request = MoveRequest(original.StartUtc.AddMinutes(15));
        await AssertStatus(await anonymous.PostAsJsonAsync(route, request), HttpStatusCode.Unauthorized);
        await AssertStatus(await doctor.PostAsJsonAsync(route, request), HttpStatusCode.Forbidden);
        foreach (var foreign in new[] { sameClinic, otherClinic })
            await AssertStatus(await foreign.PostAsJsonAsync(route + "?clinicId=101&userId=11", new
            {
                request.StartUtc, request.RequestId, clinicId = 101, userId = 11, patientId = 41
            }), HttpStatusCode.NotFound);
        await AssertStatus(await owner.PostAsJsonAsync(route, request with { RequestId = Guid.Empty }), HttpStatusCode.BadRequest);
        await AssertStatus(await owner.PostAsJsonAsync(route, request with { StartUtc = "2026-11-02T09:30:00" }), HttpStatusCode.BadRequest);
        await AssertStatus(await owner.PostAsJsonAsync(route, MoveRequest(original.StartUtc)), HttpStatusCode.Conflict);
        await AssertStatus(await owner.PostAsJsonAsync(route, MoveRequest(original.StartUtc.AddDays(35))), HttpStatusCode.BadRequest);
        app.Time.Now = original.StartUtc;
        await AssertStatus(await owner.PostAsJsonAsync(route, request), HttpStatusCode.Conflict);
        Assert.Equal(original, await owner.GetFromJsonAsync<AppointmentResponse>($"{Url}/{original.Id}"));
        Assert.Equal(1, await Count(app));
        Assert.Equal(3, (await Outbox(app)).Length);
    }

    [Fact]
    public async Task Reschedule_accepts_overlap_with_source_and_replays_without_duplicate_or_obsolete_notifications()
    {
        using var app = await App();
        using var owner = await app.AsAsync(11);
        var original = await Book(owner);
        var request = MoveRequest(original.StartUtc.AddMinutes(15));
        var route = MoveUrl(original.Id);
        using var success = await owner.PostAsJsonAsync(route + "?clinicId=202", new
        {
            request.StartUtc, request.RequestId, doctorProfileId = 36, serviceId = 61, clinicId = 202
        });
        Assert.Equal(HttpStatusCode.OK, success.StatusCode);
        var next = (await success.Content.ReadFromJsonAsync<AppointmentResponse>())!;
        Assert.NotEqual(original.Id, next.Id);
        Assert.Equal(original.DoctorProfileId, next.DoctorProfileId);
        Assert.Equal(original.ServiceId, next.ServiceId);
        Assert.Equal(original.StartUtc.AddMinutes(15), next.StartUtc);
        Assert.Equal("Confirmed", next.Status);
        Assert.Equal(original with { Status = "Cancelled" }, await owner.GetFromJsonAsync<AppointmentResponse>($"{Url}/{original.Id}"));
        using var replay = await owner.PostAsJsonAsync(route, request);
        Assert.Equal(HttpStatusCode.OK, replay.StatusCode);
        Assert.Equal(next, await replay.Content.ReadFromJsonAsync<AppointmentResponse>());
        await AssertStatus(await owner.PostAsJsonAsync(route, MoveRequest(next.StartUtc)), HttpStatusCode.Conflict);
        await AssertStatus(await owner.PostAsJsonAsync(route, request with { StartUtc = next.StartUtc.AddMinutes(15).ToString("O") }), HttpStatusCode.Conflict);

        app.Time.Now = original.StartUtc.AddHours(-24);
        await Drain(app);
        var rows = await Outbox(app);
        Assert.Equal(6, rows.Length);
        Assert.DoesNotContain(rows, n => n.Event == NotificationEvent.Cancelled);
        Assert.All(rows.Where(n => n.AppointmentId == original.Id), n => Assert.Equal(NotificationState.Suppressed, n.State));
        var reminder = Assert.Single(rows, n => n.AppointmentId == next.Id && n.Event == NotificationEvent.Reminder);
        Assert.Equal(next.StartUtc.AddHours(-24).UtcTicks, reminder.DueUtcTicks);
        var rescheduledMail = Assert.Single(app.Mail.Sent);
        Assert.Equal("SuvdDent | Цагийн захиалга шилжлээ", rescheduledMail.Subject);
        Assert.Contains("Өмнөх цаг: 2026-11-02 09:15", rescheduledMail.Body);
        Assert.Contains("Огноо, цаг: 2026-11-02 09:30", rescheduledMail.Body);
        Assert.Contains("Өмнөх цаг хүчингүй болсон", rescheduledMail.Html);
        Assert.Contains("09:30", Assert.Single(app.Sms.Sent).Body);
        app.Time.Now = next.StartUtc.AddHours(-24);
        await Drain(app);
        Assert.Equal(2, app.Sms.Sent.Count);

        await AssertStatus(await owner.PostAsJsonAsync(MoveUrl(next.Id), MoveRequest(next.StartUtc.AddHours(1))), HttpStatusCode.OK);
        using var historical = await owner.PostAsJsonAsync(route, request);
        Assert.Equal(HttpStatusCode.OK, historical.StatusCode);
        Assert.Equal(next with { Status = "Cancelled" }, await historical.Content.ReadFromJsonAsync<AppointmentResponse>());
        Assert.Equal(3, await Count(app));
    }

    [Theory]
    [InlineData("doctor")] [InlineData("patient")] [InlineData("commit")]
    public async Task Reschedule_failure_preserves_source_and_outbox_without_a_move_record(string mode)
    {
        using var app = await App();
        using var owner = await app.AsAsync(11);
        using var other = await app.AsAsync(27);
        var original = await Book(owner);
        var replacementStart = original.StartUtc.AddHours(2);
        if (mode == "doctor") await Book(other, Request(replacementStart.ToString("O")));
        if (mode == "patient") await Book(owner, Request(replacementStart.ToString("O"), doctor: 36));
        var before = await BookingState(app);
        app.Failure.Enabled = mode == "commit";
        await AssertStatus(await owner.PostAsJsonAsync(MoveUrl(original.Id), MoveRequest(replacementStart)),
            mode == "commit" ? HttpStatusCode.ServiceUnavailable : HttpStatusCode.Conflict);
        app.Failure.Enabled = false;
        Assert.Equal(original, await owner.GetFromJsonAsync<AppointmentResponse>($"{Url}/{original.Id}"));
        Assert.Equal(before, await BookingState(app));
    }

    [Theory]
    [InlineData("move")] [InlineData("book")] [InlineData("cancel")] [InlineData("retry")]
    public async Task Reschedule_serializes_competing_writes_by_independent_connections(string competitor)
    {
        using var app = await App();
        using var owner = await app.AsAsync(11);
        using var rival = await app.AsAsync(competitor == "book" ? 27 : 11);
        var original = await Book(owner);
        var newStart = original.StartUtc.AddHours(2);
        var request = MoveRequest(newStart);
        var gate = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        var first = Task.Run(async () => { await gate.Task; return await owner.PostAsJsonAsync(MoveUrl(original.Id), request); });
        var second = Task.Run(async () =>
        {
            await gate.Task;
            return competitor switch
            {
                "move" => await rival.PostAsJsonAsync(MoveUrl(original.Id), MoveRequest(newStart.AddHours(1))),
                "retry" => await rival.PostAsJsonAsync(MoveUrl(original.Id), request),
                "book" => await rival.PostAsJsonAsync(Url, Request(newStart.ToString("O"))),
                _ => await rival.PostAsync($"{Url}/{original.Id}/cancel", null)
            };
        });
        gate.SetResult();
        using var moved = await first;
        using var competing = await second;
        Assert.Contains(moved.StatusCode, new[] { HttpStatusCode.OK, HttpStatusCode.Conflict, HttpStatusCode.ServiceUnavailable });
        Assert.Contains(competing.StatusCode, competitor == "book"
            ? new[] { HttpStatusCode.Created, HttpStatusCode.Conflict }
            : competitor == "cancel" ? new[] { HttpStatusCode.OK, HttpStatusCode.Conflict }
            : new[] { HttpStatusCode.OK, HttpStatusCode.Conflict, HttpStatusCode.ServiceUnavailable });
        var wasMoved = moved.StatusCode == HttpStatusCode.OK;
        var competitorWon = competing.StatusCode is HttpStatusCode.OK or HttpStatusCode.Created;
        Assert.True(wasMoved || competitorWon);
        if (competitor is "move" or "book") Assert.False(wasMoved && competitorWon);
        if (competitor == "retry")
        {
            using var retry = await owner.PostAsJsonAsync(MoveUrl(original.Id), request);
            Assert.Equal(HttpStatusCode.OK, retry.StatusCode);
            var recorded = await retry.Content.ReadFromJsonAsync<AppointmentResponse>();
            if (wasMoved) Assert.Equal(recorded, await moved.Content.ReadFromJsonAsync<AppointmentResponse>());
            if (competitorWon) Assert.Equal(recorded, await competing.Content.ReadFromJsonAsync<AppointmentResponse>());
        }
        await Mutate(app, async db =>
        {
            var moves = await db.AppointmentReschedules.ToArrayAsync();
            var active = await db.Appointments.Where(a => a.Status == AppointmentStatus.Confirmed).ToArrayAsync();
            if (wasMoved || ((competitor is "move" or "retry") && competitorWon))
            {
                Assert.Single(moves);
                Assert.Equal(Assert.Single(active).Id, moves[0].ReplacementId);
                Assert.Equal(original.Id, moves[0].SourceId);
                Assert.DoesNotContain(await Outbox(app), n => n.Event == NotificationEvent.Cancelled);
            }
            else
            {
                Assert.Empty(moves);
                Assert.Equal(competitor == "book" ? 2 : 0, active.Length);
            }
        });
    }

    [Theory]
    [InlineData(0, 401)] [InlineData(13, 403)] [InlineData(15, 403)] [InlineData(16, 403)]
    public async Task Cancellation_HTTP_requires_authenticated_patient(int user, int expected)
    {
        using var app = await App();
        using var client = user == 0 ? app.Client() : await app.AsAsync(user);
        await AssertStatus(await client.PostAsync(Url + "/1/cancel", null), (HttpStatusCode)expected);
        Assert.Empty(await Outbox(app));
    }

    [Fact]
    public async Task Cancellation_HTTP_returns_existing_DTO_replays_and_queues_once()
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        var booked = await Book(client);
        // Arbitrary body/query identities must not replace authenticated claims.
        using var response = await client.PostAsJsonAsync(Url + "/" + booked.Id + "/cancel?clinicId=202&userId=12",
            new { clinicId = 202, userId = 12, patientId = 42 });
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var cancelled = await response.Content.ReadFromJsonAsync<AppointmentResponse>();
        Assert.Equal(booked with { Status = "Cancelled" }, cancelled);
        using var retry = await client.PostAsync(Url + "/" + booked.Id + "/cancel", null);
        Assert.Equal(HttpStatusCode.OK, retry.StatusCode);
        Assert.Equal(cancelled, await retry.Content.ReadFromJsonAsync<AppointmentResponse>());
        Assert.Equal(cancelled, await client.GetFromJsonAsync<AppointmentResponse>(Url + "/" + booked.Id));
        var rows = await Outbox(app);
        Assert.Equal(5, rows.Length);
        var cancellation = rows.Where(x => x.Event == NotificationEvent.Cancelled).ToArray();
        Assert.Equal(2, cancellation.Length);
        Assert.Contains(cancellation, x => x.Channel == NotificationChannel.Email);
        Assert.Contains(cancellation, x => x.Channel == NotificationChannel.Sms);
        Assert.All(cancellation, x => { Assert.Equal(101, x.ClinicId); Assert.Equal(booked.Id, x.AppointmentId); });
        Assert.Empty(app.Mail.Sent); Assert.Empty(app.Sms.Sent);
    }

    [Fact]
    public async Task Cancellation_HTTP_enforces_owner_and_clinic_even_with_spoofed_identity()
    {
        using var app = await App(); using var owner = await app.AsAsync(11);
        using var other = await app.AsAsync(27); using var foreign = await app.AsAsync(12, 202);
        var booked = await Book(owner);
        foreach (var client in new[] { other, foreign })
            await AssertStatus(await client.PostAsJsonAsync(Url + "/" + booked.Id + "/cancel?clinicId=101&userId=11",
                new { clinicId = 101, userId = 11, patientId = 41 }), HttpStatusCode.NotFound);
        Assert.Equal(3, (await Outbox(app)).Length);
        await Mutate(app, async db => Assert.Equal(AppointmentStatus.Confirmed, (await db.Appointments.SingleAsync()).Status));
    }

    [Fact]
    public async Task Cancellation_HTTP_preserves_invalid_missing_started_and_rollback_results()
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        await AssertStatus(await client.PostAsync(Url + "/0/cancel", null), HttpStatusCode.BadRequest);
        await AssertStatus(await client.PostAsync(Url + "/-1/cancel", null), HttpStatusCode.BadRequest);
        await AssertStatus(await client.PostAsync(Url + "/2147483647/cancel", null), HttpStatusCode.NotFound);
        var booked = await Book(client);
        app.Failure.Enabled = true;
        await AssertStatus(await client.PostAsync(Url + "/" + booked.Id + "/cancel", null), HttpStatusCode.Conflict);
        app.Failure.Enabled = false;
        app.Time.Now = booked.StartUtc;
        await AssertStatus(await client.PostAsync(Url + "/" + booked.Id + "/cancel", null), HttpStatusCode.Conflict);
        app.Time.Now = booked.StartUtc.AddMinutes(1);
        await AssertStatus(await client.PostAsync(Url + "/" + booked.Id + "/cancel", null), HttpStatusCode.Conflict);
        Assert.DoesNotContain(await Outbox(app), x => x.Event == NotificationEvent.Cancelled);
    }

    [Theory]
    [InlineData("no-consent")] [InlineData("unverified")] [InlineData("email-only")]
    public async Task Cancellation_HTTP_preserves_notification_consent_and_contact_rules(string scenario)
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        var booked = await Book(client);
        await Mutate(app, async db =>
        {
            var preference = await db.Set<NotificationPreference>().SingleAsync();
            if (scenario == "no-consent") db.Remove(preference);
            if (scenario == "email-only") preference.SmsEnabled = false;
            if (scenario == "unverified")
            {
                var user = await db.Users.SingleAsync(x => x.Id == 11);
                user.IsEmailVerified = false; user.IsPhoneVerified = false;
            }
            await db.SaveChangesAsync();
        });
        await AssertStatus(await client.PostAsync(Url + "/" + booked.Id + "/cancel", null), HttpStatusCode.OK);
        var rows = (await Outbox(app)).Where(x => x.Event == NotificationEvent.Cancelled).ToArray();
        if (scenario == "email-only") Assert.Equal(NotificationChannel.Email, Assert.Single(rows).Channel);
        else Assert.Empty(rows);
    }
    [Fact]
    public async Task HTTP_consent_withdrawal_suppresses_already_queued_email_sms_and_reminder()
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        var booked = await Book(client);
        using var response = await client.PutAsJsonAsync("/api/notification-preferences/me",
            new { emailEnabled = false, smsEnabled = false });
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        app.Time.Now = booked.StartUtc.AddHours(-24);
        await Drain(app);
        Assert.Empty(app.Mail.Sent); Assert.Empty(app.Sms.Sent);
        Assert.All(await Outbox(app), x => Assert.Equal(NotificationState.Suppressed, x.State));
    }

    [Fact]
    public async Task HTTP_consent_does_not_make_unverified_phone_eligible_for_queueing()
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        await Mutate(app, async db =>
        {
            (await db.Users.SingleAsync(x => x.Id == 11)).IsPhoneVerified = false;
            await db.SaveChangesAsync();
        });
        using var response = await client.PutAsJsonAsync("/api/notification-preferences/me",
            new { emailEnabled = true, smsEnabled = true });
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        await Book(client);
        Assert.Equal(NotificationChannel.Email, Assert.Single(await Outbox(app)).Channel);
        await Drain(app);
        Assert.Single(app.Mail.Sent); Assert.Empty(app.Sms.Sent);
    }
    private static async Task Drain(Factory app)
    {
        for (var i = 0; i < 20; i++)
        {
            using var scope = app.Services.CreateScope();
            if (!await scope.ServiceProvider.GetRequiredService<NotificationProcessor>().ProcessOneAsync()) return;
        }
        throw new InvalidOperationException("Unexpected notification loop.");
    }

    private static async Task<NotificationOutbox[]> Outbox(Factory app)
    {
        using var scope = app.Services.CreateScope();
        return await scope.ServiceProvider.GetRequiredService<AppDbContext>().Set<NotificationOutbox>()
            .AsNoTracking().ToArrayAsync();
    }

    private static async Task<AppointmentResult> Cancel(Factory app, int id, int clinic = 101, int user = 11)
    {
        using var scope = app.Services.CreateScope();
        return await scope.ServiceProvider.GetRequiredService<AppointmentService>().Cancel(clinic, user, id);
    }

    [Fact]
    public async Task Darkhan_email_encodes_display_values_and_has_no_external_resources()
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        await Mutate(app, async db =>
        {
            (await db.Clinics.SingleAsync(c => c.Id == 101)).Name = "Дархан-Уул • Suvd Dent";
            (await db.Users.SingleAsync(u => u.Id == 11 && u.ClinicId == 101)).FullName = "Patient <b> & test";
            (await db.Services.SingleAsync(service => service.Id == 51)).Name = "Service <script> & test";
            var doctor = await db.DoctorProfiles.Where(d => d.Id == 31 && d.ClinicId == 101).Select(d => d.User).SingleAsync();
            doctor.FullName = "Doctor <i> & test";
            await db.SaveChangesAsync();
        });
        await Book(client);
        await Drain(app);
        var mail = Assert.Single(app.Mail.Sent);
        Assert.Contains("Дархан-Уул, Дархан сум • төв салбар", mail.Body);
        Assert.Contains("Patient <b> & test", mail.Body);
        Assert.Contains("Patient &lt;b&gt; &amp; test", mail.Html);
        Assert.Contains("Service &lt;script&gt; &amp; test", mail.Html);
        Assert.Contains("Doctor &lt;i&gt; &amp; test", mail.Html);
        Assert.DoesNotContain("<script>", mail.Html);
        Assert.DoesNotContain("https://", mail.Html);
        Assert.DoesNotContain("http://", mail.Html);
    }

    [Fact]
    public async Task Confirmation_outbox_is_transactional_unique_and_sends_both_channels()
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        var request = Request(); var booked = await Book(client, request);
        Assert.Empty(app.Mail.Sent); Assert.Empty(app.Sms.Sent);
        var rows = await Outbox(app);
        Assert.Equal(3, rows.Length);
        Assert.All(rows, x => Assert.Equal(booked.Id, x.AppointmentId));
        var reminder = Assert.Single(rows, x => x.Event == NotificationEvent.Reminder);
        Assert.Equal(booked.StartUtc.AddHours(-24).UtcTicks, reminder.DueUtcTicks);
        await AssertStatus(await client.PostAsJsonAsync(Url, request), HttpStatusCode.OK);
        await AssertStatus(await client.PostAsJsonAsync(Url, request with {DoctorProfileId = 36}), HttpStatusCode.Conflict);
        Assert.Equal(3, (await Outbox(app)).Length);
        await Drain(app);
        var confirmation = Assert.Single(app.Mail.Sent);
        Assert.Equal("user11@example.invalid", confirmation.Recipient);
        Assert.Equal("SuvdDent | Цагийн захиалга баталгаажлаа", confirmation.Subject);
        Assert.Contains("Захиалгын дугаар: #" + booked.Id, confirmation.Body);
        Assert.Contains("Үйлчилгээ: Synthetic treatment", confirmation.Body);
        Assert.Contains("Байршил: Synthetic address", confirmation.Body);
        Assert.Contains("Төлөв: Баталгаажсан", confirmation.Body);
        Assert.Contains("SuvdDent", confirmation.Html);
        var sms = Assert.Single(app.Sms.Sent);
        Assert.Equal("00000011", sms.Recipient);
        Assert.Contains("Таны захиалга баталгаажлаа.\nДэлгэрэнгүй мэдээллийг харах бол\nапп руу нэвтэрнэ үү.", sms.Body);
        Assert.Contains("2026-11-02 09:15 (Asia/Ulaanbaatar)", sms.Body);
        await Drain(app);
        Assert.Single(app.Mail.Sent); Assert.Single(app.Sms.Sent);
    }

    [Fact]
    public async Task Failed_transport_retries_with_stable_key_without_rebooking()
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        app.Mail.Fail = true; app.Sms.Fail = true;
        var request = Request(); await Book(client, request);
        await Drain(app);
        Assert.Empty(app.Mail.Sent); Assert.Empty(app.Sms.Sent);
        Assert.Equal(2, (await Outbox(app)).Count(x => x.Attempts == 1));
        await Drain(app); // backoff has not elapsed
        Assert.Single(app.Mail.AttemptKeys);
        app.Mail.Fail = false; app.Sms.Fail = false;
        app.Time.Now = app.Time.Now.AddMinutes(1);
        await Drain(app);
        Assert.Single(app.Mail.Sent); Assert.Single(app.Sms.Sent);
        Assert.Single(app.Mail.AttemptKeys.Distinct()); Assert.Single(app.Sms.AttemptKeys.Distinct());
        await AssertStatus(await client.PostAsJsonAsync(Url, request), HttpStatusCode.OK);
        Assert.Equal(1, await Count(app));
        Assert.Equal(3, (await Outbox(app)).Length);
    }

    [Fact]
    public async Task Successful_cancellation_queues_once_and_suppresses_confirmation_and_reminder()
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        var booked = await Book(client);
        Assert.Equal(200, (await Cancel(app, booked.Id)).Status);
        Assert.Equal(200, (await Cancel(app, booked.Id)).Status);
        Assert.Equal(5, (await Outbox(app)).Length);
        await Drain(app);
        Assert.Contains("Таны захиалга амжилттай цуцлагдлаа.\nШинээр цаг захиалах бол\nманай аппыг ашиглана уу.", Assert.Single(app.Sms.Sent).Body);
        var cancellation = Assert.Single(app.Mail.Sent);
        Assert.Equal("SuvdDent | Цагийн захиалга цуцлагдлаа", cancellation.Subject);
        Assert.Contains("Цуцлагдсан цаг: 2026-11-02 09:15", cancellation.Body);
        Assert.Contains("Та энэ цагт ирэх шаардлагагүй", cancellation.Html);
        app.Time.Now = booked.StartUtc.AddHours(-24);
        await Drain(app);
        Assert.Equal(3, (await Outbox(app)).Count(x => x.State == NotificationState.Suppressed));
        Assert.Single(app.Sms.Sent);
    }

    [Fact]
    public async Task Failed_or_foreign_cancellation_never_queues_notifications()
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        var booked = await Book(client);
        Assert.Equal(404, (await Cancel(app, booked.Id, 202, 12)).Status);
        Assert.Equal(404, (await Cancel(app, booked.Id, 101, 27)).Status);
        Assert.Equal(404, (await Cancel(app, int.MaxValue)).Status);
        app.Failure.Enabled = true;
        Assert.Equal(409, (await Cancel(app, booked.Id)).Status);
        app.Failure.Enabled = false;
        Assert.DoesNotContain(await Outbox(app), x => x.Event == NotificationEvent.Cancelled);
        await Mutate(app, async db => Assert.Equal(AppointmentStatus.Confirmed, (await db.Appointments.SingleAsync()).Status));
    }

    [Fact]
    public async Task Reminder_sends_only_when_due()
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        var booked = await Book(client); await Drain(app);
        app.Time.Now = booked.StartUtc.AddHours(-24).AddTicks(-1); await Drain(app);
        Assert.Single(app.Sms.Sent);
        app.Time.Now = booked.StartUtc.AddHours(-24); await Drain(app);
        Assert.Equal(2, app.Sms.Sent.Count);
        Assert.Contains("24 цагийн дараа", app.Sms.Sent.Last().Body);
        await Drain(app); Assert.Equal(2, app.Sms.Sent.Count);
    }

    private sealed class ReminderBoundaryClock(DateTimeOffset scan, DateTimeOffset dispatch) : TimeProvider
    {
        private bool _scanned;
        public override DateTimeOffset GetUtcNow()
        {
            if (_scanned) return dispatch;
            _scanned = true;
            return scan;
        }
    }

    [Fact]
    public async Task Reminder_retry_crossing_start_during_processing_is_suppressed_without_another_attempt()
    {
        using var app = await App();
        using var client = await app.AsAsync(11);
        var booked = await Book(client);
        await Drain(app);
        Assert.Single(app.Sms.Sent);

        app.Sms.Fail = true;
        app.Time.Now = booked.StartUtc.AddHours(-24);
        await Drain(app);
        var pending = Assert.Single(await Outbox(app), x => x.Event == NotificationEvent.Reminder);
        Assert.Equal(NotificationState.Pending, pending.State);
        Assert.Equal(1, pending.Attempts);
        var key = pending.Id.ToString("N");
        Assert.Single(app.Sms.AttemptKeys, k => k == key);

        app.Sms.Fail = false;
        using var scope = app.Services.CreateScope();
        var processor = new NotificationProcessor(scope.ServiceProvider.GetRequiredService<AppDbContext>(),
            new ReminderBoundaryClock(booked.StartUtc.AddTicks(-1), booked.StartUtc), app.Mail, app.Sms);
        Assert.True(await processor.ProcessOneAsync());
        var suppressed = Assert.Single(await Outbox(app), x => x.Id == pending.Id);
        Assert.Equal(NotificationState.Suppressed, suppressed.State);
        Assert.Equal(1, suppressed.Attempts);
        Assert.Null(suppressed.SentUtcTicks);
        Assert.Single(app.Sms.AttemptKeys, k => k == key);
        Assert.Single(app.Sms.Sent);
    }

    [Fact]
    public async Task Overdue_reminder_is_suppressed_after_appointment_starts()
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        var booked = await Book(client); await Drain(app);
        app.Time.Now = booked.StartUtc;
        await Drain(app);
        Assert.Single(app.Sms.Sent);
        Assert.Equal(NotificationState.Suppressed,
            Assert.Single(await Outbox(app), x => x.Event == NotificationEvent.Reminder).State);
    }

    [Fact]
    public async Task Started_appointment_cannot_be_cancelled_or_queue_cancellation()
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        var booked = await Book(client);
        app.Time.Now = booked.StartUtc;
        Assert.Equal(409, (await Cancel(app, booked.Id)).Status);
        Assert.DoesNotContain(await Outbox(app), x => x.Event == NotificationEvent.Cancelled);
    }
    [Fact]
    public async Task Late_booking_has_no_twenty_four_hour_reminder()
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        app.Time.Now = new(2026,11,2,0,0,0,TimeSpan.Zero);
        await Book(client);
        Assert.Equal(2, (await Outbox(app)).Length);
        Assert.DoesNotContain(await Outbox(app), x => x.Event == NotificationEvent.Reminder);
    }

    [Theory]
    [InlineData("optout")] [InlineData("unverified")] [InlineData("changed")] [InlineData("inactive")]
    public async Task Delivery_rechecks_consent_contact_and_user(string scenario)
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        await Book(client);
        await Mutate(app, async db =>
        {
            var user = await db.Users.SingleAsync(x => x.Id == 11);
            if (scenario == "optout")
            {
                var consent = await db.Set<NotificationPreference>().SingleAsync();
                consent.EmailEnabled = false; consent.SmsEnabled = false;
            }
            if (scenario == "unverified") { user.IsEmailVerified = false; user.IsPhoneVerified = false; }
            if (scenario == "changed") { user.Email = "changed@example.invalid"; user.Phone = "99999999"; }
            if (scenario == "inactive") user.IsActive = false;
            await db.SaveChangesAsync();
        });
        app.Time.Now = app.Time.Now.AddHours(2);
        await Drain(app);
        Assert.Empty(app.Mail.Sent); Assert.Empty(app.Sms.Sent);
        Assert.All(await Outbox(app), x => Assert.Equal(NotificationState.Suppressed, x.State));
    }

    [Theory]
    [InlineData(false)] [InlineData(true)]
    public async Task Queue_requires_consent_and_verified_phone(bool missingConsent)
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        await Mutate(app, async db =>
        {
            if (missingConsent) db.Remove(await db.Set<NotificationPreference>().SingleAsync());
            else (await db.Users.SingleAsync(x => x.Id == 11)).IsPhoneVerified = false;
            await db.SaveChangesAsync();
        });
        await Book(client);
        var rows = await Outbox(app);
        if (missingConsent) Assert.Empty(rows);
        else Assert.Equal(NotificationChannel.Email, Assert.Single(rows).Channel);
    }

    [Fact]
    public async Task Email_failure_does_not_block_sms_delivery()
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        app.Mail.Fail = true;
        await Book(client); await Drain(app);
        Assert.Empty(app.Mail.Sent); Assert.Single(app.Sms.Sent);
        Assert.Equal(NotificationState.Pending, Assert.Single(await Outbox(app),
            x => x.Event == NotificationEvent.Confirmed && x.Channel == NotificationChannel.Email).State);
    }

    [Fact]
    public async Task Email_consent_withdrawn_during_backoff_suppresses_confirmation_retry()
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        app.Mail.Fail = true;
        await Book(client);
        await Drain(app);
        var pending = Assert.Single(await Outbox(app),
            x => x.Event == NotificationEvent.Confirmed && x.Channel == NotificationChannel.Email);
        Assert.Equal(NotificationState.Pending, pending.State);
        Assert.Equal(1, pending.Attempts);
        Assert.True(pending.NextAttemptUtcTicks > app.Time.Now.UtcTicks);
        Assert.Single(app.Mail.AttemptKeys);

        using var response = await client.PutAsJsonAsync("/api/notification-preferences/me",
            new { emailEnabled = false, smsEnabled = true });
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        app.Mail.Fail = false;
        app.Time.Now = new DateTimeOffset(pending.NextAttemptUtcTicks, TimeSpan.Zero);
        await Drain(app);

        var suppressed = Assert.Single(await Outbox(app), x => x.Id == pending.Id);
        Assert.Equal(NotificationState.Suppressed, suppressed.State);
        Assert.Equal(1, suppressed.Attempts);
        Assert.Null(suppressed.SentUtcTicks);
        Assert.Single(app.Mail.AttemptKeys);
        Assert.Empty(app.Mail.Sent);
    }

    [Fact]
    public async Task Exhausted_delivery_stops_retrying()
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        app.Mail.Fail = true; app.Sms.Fail = true;
        await Book(client);
        for (var i = 0; i < 8; i++)
        {
            await Drain(app);
            app.Time.Now = app.Time.Now.AddHours(2);
        }
        var immediate = (await Outbox(app)).Where(x => x.Event == NotificationEvent.Confirmed).ToArray();
        Assert.All(immediate, x => { Assert.Equal(NotificationState.Failed, x.State); Assert.Equal(8, x.Attempts); });
        var attempts = app.Mail.AttemptKeys.Count;
        await Drain(app); Assert.Equal(attempts, app.Mail.AttemptKeys.Count);
    }

    [Fact]
    public async Task Two_processors_do_not_deliver_the_same_record()
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        await Book(client);
        await Task.WhenAll(Task.Run(() => Drain(app)), Task.Run(() => Drain(app)));
        Assert.Single(app.Mail.Sent); Assert.Single(app.Sms.Sent);
        Assert.Equal(2, (await Outbox(app)).Count(x => x.State == NotificationState.Sent));
    }
    [Fact]
    public async Task Valid_booking_uses_trusted_snapshots_and_UTC_and_is_readable_with_pagination()
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        var row = await Book(client);
        Assert.Equal(new DateTimeOffset(2026, 11, 2, 1, 15, 0, TimeSpan.Zero), row.StartUtc);
        Assert.Equal(TimeSpan.Zero, row.StartUtc.Offset); Assert.Equal(row.StartUtc.AddMinutes(30), row.EndUtc);
        Assert.Equal(row.StartUtc.AddMinutes(-5), row.OccupiedStartUtc); Assert.Equal(row.EndUtc.AddMinutes(10), row.OccupiedEndUtc);
        Assert.Equal("Asia/Ulaanbaatar", row.ClinicTimeZoneId); Assert.Equal("Confirmed", row.Status);
        Assert.Equal(row, await client.GetFromJsonAsync<AppointmentResponse>($"{Url}/{row.Id}"));
        var page = await client.GetFromJsonAsync<AppointmentPage>($"{Url}/me?page=1&pageSize=1");
        Assert.Equal(row, Assert.Single(page!.Items));
        Assert.Empty((await client.GetFromJsonAsync<AppointmentPage>($"{Url}/me?page=2&pageSize=1"))!.Items);
        await AssertStatus(await client.GetAsync($"{Url}/me?page=0"), HttpStatusCode.BadRequest);
        await AssertStatus(await client.GetAsync($"{Url}/me?pageSize=101"), HttpStatusCode.BadRequest);
        await Mutate(app, async db =>
        {
            var stored = await db.Appointments.SingleAsync();
            Assert.Equal(41, stored.PatientId); Assert.Equal(101, stored.ClinicId);
            Assert.Equal(30, stored.DurationMinutesSnapshot); Assert.Equal(5, stored.BufferBeforeMinutesSnapshot);
            Assert.Equal(10, stored.BufferAfterMinutesSnapshot);
        });
    }

    [Fact]
    public async Task Catalog_is_tenant_scoped_active_published_and_safe_and_existing_endpoints_work()
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        using var scope = app.Services.CreateScope();
        var document = scope.ServiceProvider.GetRequiredService<ISwaggerProvider>().GetSwagger("v1");
        foreach (var (route, itemType) in new[]
        {
            ("services", nameof(BookingServiceResponse)),
            ("doctors", nameof(BookingDoctorResponse))
        })
        {
            var ok = document.Paths[$"{Url}/{route}"].Operations![HttpMethod.Get].Responses!["200"];
            var list = ok.Content!["application/json"].Schema!;
            Assert.Equal(JsonSchemaType.Array, list.Type);
            Assert.Equal(itemType, Assert.IsType<OpenApiSchemaReference>(list.Items).Reference.Id);
        }

        var services = await client.GetFromJsonAsync<BookingServiceResponse[]>($"{Url}/services?clinicId=202");
        Assert.Equal(51, Assert.Single(services!).Id);
        var doctors = await client.GetFromJsonAsync<BookingDoctorResponse[]>($"{Url}/doctors?serviceId=51");
        Assert.Equal(new[] {31, 36}, doctors!.Select(d => d.Id));
        await AssertStatus(await client.GetAsync($"{Url}/doctors?serviceId=61"), HttpStatusCode.NotFound);
        await AssertStatus(await client.GetAsync($"{Url}/doctors?serviceId=0"), HttpStatusCode.BadRequest);
        foreach (var path in new[] { "/api/Doctors", "/api/Patients/me", "/api/Services?clinicId=101" })
            await AssertStatus(await client.GetAsync(path), HttpStatusCode.OK);
        var json = await client.GetStringAsync($"{Url}/doctors?serviceId=51");
        foreach (var hidden in new[] { "email", "password", "phone", "userId", "medicalNotes" })
            Assert.DoesNotContain(hidden, json, StringComparison.OrdinalIgnoreCase);
    }

    private static async Task<string> BookingState(Factory app)
    {
        using var scope = app.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        return JsonSerializer.Serialize(new
        {
            Appointments = await db.Appointments.OrderBy(a => a.Id).ToArrayAsync(),
            Moves = await db.AppointmentReschedules.ToArrayAsync(),
            Notifications = await db.Set<NotificationOutbox>().OrderBy(n => n.Id).ToArrayAsync()
        });
    }

    [Theory]
    [InlineData(0, 101, HttpStatusCode.Unauthorized)]
    [InlineData(13, 101, HttpStatusCode.Forbidden)] // Doctor
    [InlineData(15, 101, HttpStatusCode.Forbidden)] // Director
    [InlineData(16, 101, HttpStatusCode.Forbidden)] // Nurse
    [InlineData(28, 101, HttpStatusCode.Forbidden)] // Accountant
    [InlineData(27, 101, HttpStatusCode.NotFound)] // Another patient
    [InlineData(12, 202, HttpStatusCode.NotFound)] // Another clinic
    public async Task Denied_appointment_access_preserves_booking_move_history_and_outbox(
        int user, int clinic, HttpStatusCode expected)
    {
        using var app = await App();
        using var owner = await app.AsAsync(11);
        var original = await Book(owner);
        using var client = user == 0 ? app.Client() : await app.AsAsync(user, clinic);
        var before = await BookingState(app);
        var route = $"{Url}/{original.Id}";
        await AssertStatus(await client.GetAsync(route), expected);
        await AssertStatus(await client.GetAsync($"{route}/reschedule-slots?date=2026-11-02"), expected);
        await AssertStatus(await client.PostAsJsonAsync(MoveUrl(original.Id),
            MoveRequest(original.StartUtc.AddMinutes(15))), expected);
        await AssertStatus(await client.PostAsync($"{route}/cancel", null), expected);
        Assert.Equal(before, await BookingState(app));
    }

    [Theory]
    [InlineData(0, 401)] [InlineData(13, 403)] [InlineData(15, 403)] [InlineData(16, 403)]
    [InlineData(28, 403)]
    public async Task Catalog_history_notices_and_creation_require_authenticated_patient(int user, int expected)
    {
        using var app = await App(); using var client = user == 0 ? app.Client() : await app.AsAsync(user);
        foreach (var path in new[] { "/me", "/services", "/doctors?serviceId=51", "/slots?doctorProfileId=31&serviceId=51&date=2026-11-02" })
            await AssertStatus(await client.GetAsync(Url + path), (HttpStatusCode)expected);
        await AssertStatus(await client.GetAsync(NoticesUrl), (HttpStatusCode)expected);
        await AssertStatus(await client.PostAsJsonAsync(Url, Request()), (HttpStatusCode)expected);
        Assert.Equal(0, await Count(app));
        Assert.Empty(await Outbox(app));
    }

    [Theory]
    [InlineData("unverified-email", 403)] [InlineData("empty-email", 403)]
    [InlineData("missing-patient", 404)] [InlineData("inactive-patient", 404)]
    [InlineData("inactive-user", 401)] [InlineData("timezone", 409)]
    [InlineData("verifier", 409)] [InlineData("service", 404)] [InlineData("association", 404)]
    [InlineData("doctor", 404)] [InlineData("doctor-user", 404)] [InlineData("unpublished", 404)]
    public async Task Booking_rechecks_all_eligibility_inside_transaction(string scenario, int expected)
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        await Mutate(app, async db =>
        {
            switch (scenario)
            {
                case "unverified-email": (await db.Users.FindAsync(11))!.IsEmailVerified = false; break;
                case "empty-email": (await db.Users.FindAsync(11))!.Email = " "; break;
                case "missing-patient": db.Patients.Remove((await db.Patients.FindAsync(41))!); break;
                case "inactive-patient": (await db.Patients.FindAsync(41))!.IsActive = false; break;
                case "inactive-user": (await db.Users.FindAsync(11))!.IsActive = false; break;
                case "timezone":
                    var clinic = (await db.Clinics.FindAsync(101))!;
                    clinic.TimeZoneStatus = TimeZoneStatus.PendingVerification;
                    clinic.TimeZoneVerifiedAtUtc = null; clinic.TimeZoneVerifiedByUserId = null; clinic.TimeZoneVerifiedClinicId = null;
                    break;
                case "verifier": (await db.Users.FindAsync(15))!.IsActive = false; break;
                case "service": (await db.Services.FindAsync(51))!.IsActive = false; break;
                case "association": (await db.DoctorServices.SingleAsync(s => s.DoctorProfileId == 31))!.IsActive = false; break;
                case "doctor": (await db.DoctorProfiles.FindAsync(31))!.IsActive = false; break;
                case "doctor-user": (await db.Users.FindAsync(13))!.IsActive = false; break;
                case "unpublished": (await db.DoctorProfiles.FindAsync(31))!.IsPublished = false; break;
            }
            await db.SaveChangesAsync();
        });
        await AssertStatus(await client.PostAsJsonAsync(Url, Request()), (HttpStatusCode)expected);
        Assert.Equal(0, await Count(app));
    }

    [Theory]
    [InlineData(32, 51)] [InlineData(31, 61)] [InlineData(33, 51)] [InlineData(34, 51)] [InlineData(35, 51)]
    public async Task Foreign_or_hidden_resources_are_not_accessible(int doctor, int service)
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        await AssertStatus(await client.PostAsJsonAsync(Url, Request(doctor:doctor, service:service)), HttpStatusCode.NotFound);
        await AssertStatus(await client.GetAsync($"{Url}/slots?doctorProfileId={doctor}&serviceId={service}&date=2026-11-02"), HttpStatusCode.NotFound);
        Assert.Equal(0, await Count(app));
    }

    [Theory]
    [InlineData("2026-11-02T09:15:00", 400)] [InlineData("invalid", 400)]
    [InlineData("2026-11-02T09:16:00+08:00", 400)] [InlineData("2026-11-02T09:15:00.0000001+08:00", 400)]
    [InlineData("2026-10-31T09:15:00+08:00", 400)] [InlineData("2026-12-02T09:15:00+08:00", 400)]
    [InlineData("2026-11-02T09:00:00+08:00", 409)] [InlineData("2026-11-02T12:30:00+08:00", 409)]
    [InlineData("2026-11-03T09:15:00+08:00", 409)]
    public async Task Invalid_grid_dates_and_working_boundaries_are_rejected(string start, int expected)
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        await AssertStatus(await client.PostAsJsonAsync(Url, Request(start)), (HttpStatusCode)expected);
        Assert.Equal(0, await Count(app));
    }

    [Fact]
    public async Task Slots_are_actual_buffer_aware_advisory_and_remove_doctor_and_patient_conflicts()
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        var path = $"{Url}/slots?doctorProfileId=31&serviceId=51&date=2026-11-02";
        var before = await client.GetFromJsonAsync<AppointmentSlotsResponse>(path);
        Assert.Equal("Asia/Ulaanbaatar", before!.TimeZoneId);
        Assert.Equal(13, before.Slots.Length);
        Assert.Equal(1, before.Slots[0].StartUtc.Hour); Assert.Equal(15, before.Slots[0].StartUtc.Minute);
        Assert.Equal(new DateTimeOffset(2026,11,2,4,15,0,TimeSpan.Zero), before.Slots[^1].StartUtc);
        var booking = await Book(client);
        var after = await client.GetFromJsonAsync<AppointmentSlotsResponse>(path);
        Assert.DoesNotContain(after!.Slots, s => s.StartUtc.AddMinutes(-5) < booking.OccupiedEndUtc && booking.OccupiedStartUtc < s.EndUtc.AddMinutes(10));
        await AssertStatus(await client.PostAsJsonAsync(Url, Request("2026-11-02T09:30:00+08:00")), HttpStatusCode.Conflict);
        await AssertStatus(await client.PostAsJsonAsync(Url, Request("2026-11-02T09:30:00+08:00", doctor:36)), HttpStatusCode.Conflict);
        using var secondPatient = await app.AsAsync(27);
        await Book(secondPatient, Request("2026-11-02T10:00:00+08:00")); // buffered boundaries touch
        await Book(client, Request("2026-11-02T09:45:00+08:00", doctor:36)); // patient treatment boundary touches
        Assert.Equal(3, await Count(app));
        foreach (var date in new[] { "no-date", "2026-02-30", "2026-10-31", "2026-12-02" })
        {
            using var invalidDate = await client.GetAsync($"{Url}/slots?doctorProfileId=31&serviceId=51&date={date}");
            Assert.Equal(HttpStatusCode.BadRequest, invalidDate.StatusCode);
            Assert.True(invalidDate.Headers.CacheControl?.NoStore);
        }
    }

    [Fact]
    public async Task Idempotent_replay_survives_changed_configuration_and_payload_mismatch_conflicts()
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        var request = Request(); var first = await Book(client, request);
        using (var exactReplay = await client.PostAsJsonAsync(Url, request))
        {
            Assert.Equal(HttpStatusCode.OK, exactReplay.StatusCode);
            Assert.Equal(first, await exactReplay.Content.ReadFromJsonAsync<AppointmentResponse>());
        }
        Assert.Equal(1, await Count(app));
        await Mutate(app, async db => { (await db.DoctorServices.SingleAsync(s => s.DoctorProfileId == 31)).DurationMinutes = 45; await db.SaveChangesAsync(); });
        using var replay = await client.PostAsJsonAsync(Url, request with { StartUtc = "2026-11-02T01:15:00Z" });
        Assert.Equal(HttpStatusCode.OK, replay.StatusCode);
        Assert.Equal(first, await replay.Content.ReadFromJsonAsync<AppointmentResponse>());
        foreach (var different in new[] {request with {StartUtc = "2026-11-02T10:00:00+08:00"}, request with {DoctorProfileId = 36}, request with {ServiceId = 52}})
        {
            await AssertStatus(await client.PostAsJsonAsync(Url, different), HttpStatusCode.Conflict);
            Assert.Equal(1, await Count(app));
        }
        Assert.Equal(1, await Count(app));
    }

    [Fact]
    public async Task Appointment_history_and_detail_include_only_owned_display_labels_after_reschedule_and_cancel()
    {
        await using var app = await App();
        using var owner = await app.AsAsync(11);
        using var sameClinic = await app.AsAsync(27);
        using var otherClinic = await app.AsAsync(12, 202);
        var booked = await Book(owner);
        var move = await owner.PostAsJsonAsync($"{Url}/{booked.Id}/reschedule",
            new RescheduleAppointmentRequest("2026-11-02T10:15:00+08:00", Guid.NewGuid()));
        using (move)
        {
            Assert.Equal(HttpStatusCode.OK, move.StatusCode);
            var replacement = (await move.Content.ReadFromJsonAsync<AppointmentResponse>())!;
            await AssertStatus(await owner.PostAsync($"{Url}/{replacement.Id}/cancel", null), HttpStatusCode.OK);
        }
        // Historical labels come from the booking's linked catalog entities,
        // not the currently bookable catalog or selected widgets.
        await Mutate(app, async db =>
        {
            var service = await db.Services.SingleAsync(item => item.Id == 51);
            service.IsActive = false;
            var doctor = await db.DoctorProfiles.SingleAsync(item => item.Id == 31);
            doctor.IsPublished = false;
            await db.SaveChangesAsync();
        });

        using var scope = app.Services.CreateScope();
        var document = scope.ServiceProvider.GetRequiredService<ISwaggerProvider>().GetSwagger("v1");
        OpenApiSchemaReference ReadSchema(string path)
        {
            var ok = document.Paths[path].Operations![HttpMethod.Get].Responses!["200"];
            return Assert.IsType<OpenApiSchemaReference>(ok.Content!["application/json"].Schema);
        }

        Assert.Equal(nameof(AppointmentHistoryPage), ReadSchema($"{Url}/me").Reference.Id);
        var pageSchema = document.Components!.Schemas![nameof(AppointmentHistoryPage)];
        var item = Assert.IsType<OpenApiSchemaReference>(pageSchema.Properties!["items"].Items);
        Assert.Equal(nameof(AppointmentHistoryResponse), item.Reference.Id);
        Assert.Equal(item.Reference.Id, ReadSchema($"{Url}/{{id}}").Reference.Id);

        using var history = await owner.GetAsync($"{Url}/me?page=1&pageSize=10");
        Assert.Equal(HttpStatusCode.OK, history.StatusCode);
        var page = await history.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal(1, page.GetProperty("page").GetInt32());
        Assert.Equal(10, page.GetProperty("pageSize").GetInt32());
        var items = page.GetProperty("items").EnumerateArray().ToArray();
        Assert.Equal(2, items.Length);
        Assert.All(items, row =>
        {
            Assert.Equal("Synthetic user 13", row.GetProperty("doctorName").GetString());
            Assert.Equal("Synthetic treatment", row.GetProperty("serviceName").GetString());
            Assert.Equal("Cancelled", row.GetProperty("status").GetString());
        });
        using var detail = await owner.GetAsync($"{Url}/{booked.Id}");
        Assert.Equal(HttpStatusCode.OK, detail.StatusCode);
        var payload = await detail.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal("Synthetic user 13", payload.GetProperty("doctorName").GetString());
        Assert.Equal("Synthetic treatment", payload.GetProperty("serviceName").GetString());
        Assert.False(payload.TryGetProperty("email", out _));
        Assert.False(payload.TryGetProperty("clinicId", out _));
        Assert.False(payload.TryGetProperty("patientId", out _));
        foreach (var client in new[] { sameClinic, otherClinic })
        {
            await AssertStatus(await client.GetAsync($"{Url}/{booked.Id}"), HttpStatusCode.NotFound);
            var deniedPage = await client.GetFromJsonAsync<AppointmentPage>($"{Url}/me");
            Assert.Empty(deniedPage!.Items);
        }
    }

    [Fact]
    public async Task Another_patient_cannot_book_occupied_doctor_interval_with_a_new_request_key()
    {
        using var app = await App(); using var owner = await app.AsAsync(11);
        using var other = await app.AsAsync(27);
        var request = Request(); var first = await Book(owner, request);
        await AssertStatus(await other.PostAsJsonAsync(Url, request with { RequestId = Guid.NewGuid() }), HttpStatusCode.Conflict);
        await Mutate(app, async db =>
        {
            var stored = await db.Appointments.AsNoTracking().SingleAsync();
            Assert.Equal(first.Id, stored.Id);
            Assert.Equal(41, stored.PatientId);
            Assert.Equal(request.RequestId, stored.RequestId);
            Assert.Equal(first.StartUtc, stored.StartUtc);
            Assert.Equal(first.OccupiedEndUtc, stored.OccupiedEndUtc);
        });
    }

    [Theory]
    [InlineData(false)] [InlineData(true)]
    public async Task Concurrent_independent_connections_confirm_at_most_one_booking(bool duplicate)
    {
        using var app = await App(); using var a = await app.AsAsync(11); using var b = await app.AsAsync(duplicate ? 11 : 27);
        var request = Request();
        var gate = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        async Task<HttpResponseMessage> Send(HttpClient client, CreateAppointmentRequest payload)
        { await gate.Task; return await client.PostAsJsonAsync(Url, payload); }
        var first = Task.Run(() => Send(a, request));
        var second = Task.Run(() => Send(b, duplicate ? request : Request()));
        gate.SetResult(); var responses = await Task.WhenAll(first, second);
        try
        {
            Assert.Equal(1, responses.Count(r => r.StatusCode == HttpStatusCode.Created));
            Assert.All(responses, r => Assert.True(r.StatusCode == HttpStatusCode.Created || r.StatusCode == HttpStatusCode.Conflict || (duplicate && r.StatusCode == HttpStatusCode.OK)));
            Assert.Equal(1, await Count(app));
            using var retry = await a.PostAsJsonAsync(Url, request);
            Assert.Equal(duplicate || responses[0].StatusCode == HttpStatusCode.Created ? HttpStatusCode.OK : HttpStatusCode.Conflict, retry.StatusCode);
        }
        finally { foreach (var response in responses) response.Dispose(); }
    }

    [Theory]
    [InlineData("sqlite")] [InlineData("sqlite-trigger")] [InlineData("23505")] [InlineData("23P01")] [InlineData("40001")] [InlineData("40P01")]
    public async Task Failure_at_commit_rolls_back_insert_and_returns_safe_conflict(string state)
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        if (state == "sqlite-trigger")
            app.Failure.Error = new SqliteException("synthetic-private-trigger-conflict", 19, 1811);
        else if (state != "sqlite") app.Failure.Error = new DbUpdateException("synthetic-private-wrapper",
            new PostgresException("synthetic-private-provider", "ERROR", "ERROR", state));
        app.Failure.Enabled = true;
        using var failed = await client.PostAsJsonAsync(Url, Request());
        Assert.Equal(HttpStatusCode.Conflict, failed.StatusCode);
        Assert.DoesNotContain("synthetic-private", await failed.Content.ReadAsStringAsync());
        app.Failure.Enabled = false;
        Assert.Equal(0, await Count(app));
        Assert.Empty(app.Mail.Sent);
        Assert.Empty(await Outbox(app));
        await Book(client);
    }

    [Fact]
    public async Task Only_owner_can_read_bookings_and_body_cannot_supply_tenant_or_patient_authority()
    {
        using var app = await App(); using var owner = await app.AsAsync(11); using var other = await app.AsAsync(27);
        using var foreign = await app.AsAsync(12,202);
        using var created = await owner.PostAsJsonAsync(Url, new { doctorProfileId=31, serviceId=51,
            startUtc="2026-11-02T09:15:00+08:00", requestId=Guid.NewGuid(), clinicId=202, patientId=42, durationMinutes=1, status="Cancelled" });
        Assert.Equal(HttpStatusCode.Created, created.StatusCode);
        var row = (await created.Content.ReadFromJsonAsync<AppointmentResponse>())!;
        Assert.Equal("Confirmed", row.Status);
        foreach (var client in new[] { other, foreign })
        {
            await AssertStatus(await client.GetAsync($"{Url}/{row.Id}"), HttpStatusCode.NotFound);
            Assert.Empty((await client.GetFromJsonAsync<AppointmentPage>($"{Url}/me"))!.Items);
        }
        await AssertStatus(await owner.PostAsJsonAsync(Url, Request(request:Guid.Empty)), HttpStatusCode.BadRequest);
        await AssertStatus(await owner.PostAsJsonAsync(Url, Request(doctor:0)), HttpStatusCode.BadRequest);
    }
    [Fact]
    public async Task Current_time_cutoff_and_inclusive_thirtieth_local_date_are_enforced()
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        app.Time.Now = new(2026,11,2,1,30,0,TimeSpan.Zero);
        var slots = await client.GetFromJsonAsync<AppointmentSlotsResponse>($"{Url}/slots?doctorProfileId=31&serviceId=51&date=2026-11-02");
        Assert.NotEmpty(slots!.Slots);
        Assert.All(slots.Slots, s => Assert.True(s.StartUtc > app.Time.Now));
        await AssertStatus(await client.PostAsJsonAsync(Url, Request()), HttpStatusCode.Conflict);
        await AssertStatus(await client.PostAsJsonAsync(Url, Request("2026-11-02T09:30:00+08:00")), HttpStatusCode.Conflict);
        app.Time.Now = new(2026,11,1,0,0,0,TimeSpan.Zero);
        await Mutate(app, async db =>
        {
            db.DoctorWorkingHours.Add(new DoctorWorkingHours {ClinicId=101, DoctorProfileId=31, DayOfWeek=2, StartMinute=540, EndMinute=780});
            await db.SaveChangesAsync();
        });
        await Book(client, Request("2026-12-01T09:15:00+08:00"));
        await AssertStatus(await client.PostAsJsonAsync(Url, Request("2026-12-02T09:15:00+08:00")), HttpStatusCode.BadRequest);
    }

    [Fact]
    public async Task Verified_Hovd_zone_drives_slots_and_booking_instead_of_server_timezone()
    {
        using var app = await App(); using var client = await app.AsAsync(11);
        await Mutate(app, async db =>
        {
            var clinic = (await db.Clinics.FindAsync(101))!;
            clinic.ProvinceOrCapitalCode="84"; clinic.SoumOrDistrictCode="8401"; clinic.TimeZoneId="Asia/Hovd";
            await db.SaveChangesAsync();
        });
        var slots = await client.GetFromJsonAsync<AppointmentSlotsResponse>($"{Url}/slots?doctorProfileId=31&serviceId=51&date=2026-11-02");
        Assert.Equal("Asia/Hovd", slots!.TimeZoneId);
        Assert.Equal(new DateTimeOffset(2026,11,2,2,15,0,TimeSpan.Zero), slots.Slots[0].StartUtc);
        var row = await Book(client, Request("2026-11-02T09:15:00+07:00"));
        Assert.Equal(slots.Slots[0].StartUtc, row.StartUtc);
        Assert.Equal("Asia/Hovd", row.ClinicTimeZoneId);
    }

}
