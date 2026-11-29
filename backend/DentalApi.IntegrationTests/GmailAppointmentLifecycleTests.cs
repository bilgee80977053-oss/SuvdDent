using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.RegularExpressions;
using DentalApi.Contracts;
using DentalApi.Data;
using DentalApi.Models;
using DentalApi.Services;
using MailKit.Security;
using Microsoft.AspNetCore.Hosting;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;
using MimeKit;
using Xunit;

namespace DentalApi.IntegrationTests;

public sealed class GmailAppointmentLifecycleTests
{
    private const string Auth = "/api/Auth";
    private const string Appointments = "/api/appointments";
    private const string Consent = "/api/notification-preferences/me";
    private const string Recipient = "workflow-patient@example.invalid";

    private sealed class FixedClock : TimeProvider
    {
        public override DateTimeOffset GetUtcNow() => new(2026, 11, 1, 0, 0, 0, TimeSpan.Zero);
    }

    private sealed class Capture(IConfiguration config) : EmailService(config)
    {
        internal List<MimeMessage> Messages { get; } = [];

        protected override async Task TransmitAsync(MimeMessage message, string host, int port,
            SecureSocketOptions security, string username, string password, CancellationToken cancellationToken)
        {
            Assert.Equal(("smtp.synthetic.test", 587, SecureSocketOptions.StartTls), (host, port, security));
            Assert.Equal("fixture-smtp-user", username);
            Assert.Equal("fixture-smtp-password", password);
            // Capture the serialized message at the transport boundary, without any socket.
            using var bytes = new MemoryStream();
            await message.WriteToAsync(bytes, cancellationToken);
            bytes.Position = 0;
            Messages.Add(await MimeMessage.LoadAsync(bytes, cancellationToken));
        }
    }

    private sealed class Fixture : DoctorApiFactory
    {
        protected override void ConfigureWebHost(IWebHostBuilder builder)
        {
            base.ConfigureWebHost(builder);
            builder.ConfigureAppConfiguration((_, config) => config.AddInMemoryCollection(
                new Dictionary<string, string?>
                {
                    ["Email:Host"] = "smtp.synthetic.test",
                    ["Email:Port"] = "587",
                    ["Email:Username"] = "fixture-smtp-user",
                    ["Email:Password"] = "fixture-smtp-password",
                    ["Email:From"] = "SuvdDent <sender@synthetic.test>",
                    ["AppointmentEmail:Enabled"] = "true",
                    ["Notifications:WorkerEnabled"] = "false",
                    ["Notifications:Sms:Enabled"] = "false"
                }));
            builder.ConfigureServices(services =>
            {
                services.RemoveAll<TimeProvider>();
                services.AddSingleton<TimeProvider>(new FixedClock());
                services.RemoveAll<EmailService>();
                services.AddSingleton<Capture>();
                services.AddSingleton<EmailService>(sp => sp.GetRequiredService<Capture>());
            });
        }
    }

    [Fact]
    public async Task Verified_patient_receives_exact_otp_confirmation_move_and_cancellation_mime_once()
    {
        Assert.Null(Environment.GetEnvironmentVariable("NEXORA_PG_TEST_CONNECTION"));
        Assert.Null(Environment.GetEnvironmentVariable("PGPASSWORD"));
        await using var fixture = new Fixture();
        await fixture.SeedAsync();
        await SeedBookableClinic(fixture);
        var mail = fixture.Services.GetRequiredService<Capture>();
        using var client = fixture.Client();

        using var registration = await client.PostAsJsonAsync(Auth + "/register", new
        {
            fullName = "Synthetic workflow patient", email = Recipient, password = DentalApiFactory.Password,
            clinicId = 101, verificationMethod = "email"
        });
        Assert.Equal(HttpStatusCode.OK, registration.StatusCode);
        var receipt = await registration.Content.ReadFromJsonAsync<JsonElement>();
        var userId = receipt.GetProperty("userId").GetInt32();
        var registrationToken = receipt.GetProperty("registrationToken").GetString();
        Assert.False(receipt.TryGetProperty("code", out _));
        var otp = Assert.Single(mail.Messages);
        AssertMailToVerifiedRecipient(otp, "Бүртгэл баталгаажуулах код");
        Assert.IsType<TextPart>(otp.Body);
        Assert.Null(otp.HtmlBody);
        var code = Regex.Match(otp.TextBody!, @"Таны баталгаажуулах код: ([0-9]{6})").Groups[1].Value;
        Assert.Matches("^[0-9]{6}$", code);
        using var verified = await client.PostAsJsonAsync(Auth + "/verify", new { userId, registrationToken, code });
        Assert.Equal(HttpStatusCode.OK, verified.StatusCode);

        using var login = await client.PostAsJsonAsync(Auth + "/login", new
        {
            identifier = Recipient, password = DentalApiFactory.Password, clinicId = 101
        });
        Assert.Equal(HttpStatusCode.OK, login.StatusCode);
        var session = await login.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal(userId, session.GetProperty("userId").GetInt32());
        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", session.GetProperty("token").GetString());
        using var profile = await client.PostAsJsonAsync("/api/Patients/me", new
        {
            fullName = "Synthetic workflow patient", phone = "00000654", address = "Synthetic profile"
        });
        Assert.Equal(HttpStatusCode.Created, profile.StatusCode);
        var defaults = await client.GetFromJsonAsync<JsonElement>(Consent);
        Assert.False(defaults.GetProperty("emailEnabled").GetBoolean());
        Assert.True(defaults.GetProperty("isEmailVerified").GetBoolean());
        using var preference = await client.PutAsJsonAsync(Consent, new { emailEnabled = true, smsEnabled = false });
        Assert.Equal(HttpStatusCode.OK, preference.StatusCode);

        var bookingCommand = new CreateAppointmentRequest(31, 51, "2026-11-02T09:15:00+08:00", Guid.NewGuid());
        using var booked = await client.PostAsJsonAsync(Appointments, bookingCommand);
        Assert.Equal(HttpStatusCode.Created, booked.StatusCode);
        var original = (await booked.Content.ReadFromJsonAsync<AppointmentResponse>())!;
        using var sameBooking = await client.PostAsJsonAsync(Appointments, bookingCommand);
        Assert.Equal(HttpStatusCode.OK, sameBooking.StatusCode);
        Assert.Equal(original, await sameBooking.Content.ReadFromJsonAsync<AppointmentResponse>());
        Assert.Single(mail.Messages); // API enqueues; it does not send synchronously.
        await Drain(fixture);
        Assert.Equal(2, mail.Messages.Count);
        AssertAppointmentMail(mail.Messages[1], "Цагийн захиалга баталгаажлаа", original.Id, "2026-11-02 09:15");
        Assert.DoesNotContain("Өмнөх цаг", mail.Messages[1].TextBody);

        var rescheduleRoute = $"{Appointments}/{original.Id}/reschedule";
        var moveCommand = new RescheduleAppointmentRequest("2026-11-02T10:15:00+08:00", Guid.NewGuid());
        using var moved = await client.PostAsJsonAsync(rescheduleRoute, moveCommand);
        Assert.Equal(HttpStatusCode.OK, moved.StatusCode);
        var replacement = (await moved.Content.ReadFromJsonAsync<AppointmentResponse>())!;
        Assert.NotEqual(original.Id, replacement.Id);
        Assert.Equal("Confirmed", replacement.Status);
        Assert.Equal("Cancelled", (await client.GetFromJsonAsync<AppointmentResponse>($"{Appointments}/{original.Id}"))!.Status);
        using var repeatedMove = await client.PostAsJsonAsync(rescheduleRoute, moveCommand);
        Assert.Equal(replacement, await repeatedMove.Content.ReadFromJsonAsync<AppointmentResponse>());
        await Drain(fixture);
        Assert.Equal(3, mail.Messages.Count);
        AssertAppointmentMail(mail.Messages[2], "Цагийн захиалга шилжлээ", replacement.Id, "2026-11-02 10:15");
        Assert.Contains("Өмнөх цаг: 2026-11-02 09:15", mail.Messages[2].TextBody);
        Assert.Contains("2026-11-02 09:15", mail.Messages[2].HtmlBody);

        var cancelRoute = $"{Appointments}/{replacement.Id}/cancel";
        using var cancelled = await client.PostAsync(cancelRoute, null);
        Assert.Equal(HttpStatusCode.OK, cancelled.StatusCode);
        Assert.Equal("Cancelled", (await cancelled.Content.ReadFromJsonAsync<AppointmentResponse>())!.Status);
        using var cancelledReplay = await client.PostAsync(cancelRoute, null);
        Assert.Equal(HttpStatusCode.OK, cancelledReplay.StatusCode);
        await Drain(fixture);
        await Drain(fixture); // No remaining due delivery and no duplicate SMTP MIME.
        Assert.Equal(4, mail.Messages.Count);
        AssertAppointmentMail(mail.Messages[3], "Цагийн захиалга цуцлагдлаа", replacement.Id, "2026-11-02 10:15");
        Assert.Equal(4, mail.Messages.Select(x => x.MessageId).Distinct().Count());

        using var scope = fixture.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var pending = await db.Set<NotificationOutbox>().AsNoTracking().ToArrayAsync();
        Assert.All(pending, row => Assert.Equal((101, Recipient, NotificationChannel.Email), (row.ClinicId, row.Recipient, row.Channel)));
        var sent = pending.Where(row => row.State == NotificationState.Sent).ToArray();
        Assert.Equal(3, sent.Length);
        Assert.All(sent, row => Assert.Equal(1, row.Attempts));
        Assert.Equal(sent.Select(row => row.Id.ToString("N") + "@notifications.nexora.invalid").Order(),
            mail.Messages.Skip(1).Select(message => message.MessageId).Order());
        Assert.Contains(sent, row => row.AppointmentId == original.Id && row.Event == NotificationEvent.Confirmed);
        Assert.Contains(sent, row => row.AppointmentId == replacement.Id && row.Event == NotificationEvent.Confirmed);
        Assert.Contains(sent, row => row.AppointmentId == replacement.Id && row.Event == NotificationEvent.Cancelled);
        Assert.DoesNotContain(pending, row => row.Event == NotificationEvent.Reminder);
        var link = await db.AppointmentReschedules.AsNoTracking().SingleAsync();
        Assert.Equal((101, original.Id, replacement.Id), (link.ClinicId, link.SourceId, link.ReplacementId));
    }

    private static void AssertMailToVerifiedRecipient(MimeMessage message, string subject)
    {
        Assert.Equal(Recipient, Assert.Single(message.To.Mailboxes).Address);
        Assert.Equal("sender@synthetic.test", Assert.Single(message.From.Mailboxes).Address);
        Assert.Equal("SuvdDent | " + subject, message.Subject);
        Assert.EndsWith("@notifications.nexora.invalid", message.MessageId);
    }

    private static void AssertAppointmentMail(MimeMessage message, string subject, int id, string localTime)
    {
        AssertMailToVerifiedRecipient(message, subject);
        Assert.IsType<MultipartAlternative>(message.Body);
        Assert.Contains($"Захиалгын дугаар: #{id}", message.TextBody);
        Assert.Contains($"#{id}", message.HtmlBody);
        Assert.Contains("Шүдний үзлэг", message.TextBody);
        Assert.Contains("Шүдний үзлэг", message.HtmlBody);
        Assert.Contains("Synthetic doctor", message.TextBody);
        Assert.Contains("Synthetic clinic address", message.HtmlBody);
        Assert.Contains(localTime, message.TextBody);
        Assert.Contains(localTime, message.HtmlBody);
    }

    private static async Task Drain(Fixture fixture)
    {
        for (var attempts = 0; attempts < 10; attempts++)
        {
            using var scope = fixture.Services.CreateScope();
            if (!await scope.ServiceProvider.GetRequiredService<NotificationProcessor>().ProcessOneAsync())
                return;
        }
        throw new InvalidOperationException("Synthetic outbox did not drain.");
    }

    private static async Task SeedBookableClinic(Fixture fixture)
    {
        using var scope = fixture.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var clinic = await db.Clinics.SingleAsync(c => c.Id == 101);
        clinic.CountryCode = "MN";
        clinic.ProvinceOrCapitalCode = "11";
        clinic.SoumOrDistrictCode = "1101";
        clinic.AddressLine = "Synthetic clinic address";
        clinic.TimeZoneId = "Asia/Ulaanbaatar";
        clinic.TimeZoneStatus = TimeZoneStatus.Verified;
        clinic.TimeZoneVerifiedAtUtc = DateTime.UtcNow;
        clinic.TimeZoneVerifiedByUserId = 15;
        clinic.TimeZoneVerifiedClinicId = 101;
        (await db.Users.SingleAsync(user => user.Id == 13)).FullName = "Synthetic doctor";
        db.Services.Add(new Service { Id = 51, ClinicId = 101, Name = "Шүдний үзлэг", IsActive = true });
        await db.SaveChangesAsync();
        db.DoctorServices.Add(new DoctorService
        {
            ClinicId = 101, DoctorProfileId = 31, ServiceId = 51, DurationMinutes = 30, IsActive = true
        });
        await db.SaveChangesAsync();
    }
}
