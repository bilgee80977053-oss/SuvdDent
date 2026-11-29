using System.Collections.Concurrent;
using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.RegularExpressions;
using DentalApi.Data;
using DentalApi.Services;
using MailKit.Security;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;
using MimeKit;
using Xunit;

namespace DentalApi.IntegrationTests;

public sealed class MobileFunctionalMailTests
{
    private const string Allowed = "mobile-staged@example.invalid";
    private const string Other = "other@example.invalid";

    private static IConfiguration Settings(string? recipient = Allowed) =>
        new ConfigurationBuilder().AddInMemoryCollection(
            MobileFunctionalMail.Settings("sender@example.invalid", "synthetic-test-secret", null, recipient)).Build();

    [Fact]
    public async Task Optional_mobile_recipient_is_exact_and_also_guards_actual_mime_transport()
    {
        var cfg = Settings();
        var admission = new MobileFunctionalRegistrationAdmission(cfg);
        Assert.True(admission.Permits(null, Allowed.ToUpperInvariant(), "email", 1));
        Assert.False(admission.Permits(null, Other, "email", 1));
        Assert.False(admission.Permits(null, Allowed, "sms", 1));
        Assert.False(admission.Permits(null, Allowed, "email", 2));
        Assert.True(new MobileFunctionalRegistrationAdmission(Settings(null)).Permits(null, Other, "email", 1));
        Assert.Throws<FunctionalLocalFailure>(() => Settings($"{Allowed}, {Other}"));

        var transport = new Capture(cfg);
        await Assert.ThrowsAsync<InvalidOperationException>(() =>
            transport.SendAsync(Other, "A disallowed recipient", "Not delivered"));
        Assert.Empty(transport.Messages);
        await transport.SendAsync(Allowed, "Accepted recipient", "Synthetic only");
        Assert.Equal(Allowed, Assert.Single(Assert.Single(transport.Messages).To.Mailboxes).Address);
    }

    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public async Task Genuine_OTP_activation_attempts_one_confirmation_after_commit_and_survives_provider_failure(bool failConfirmation)
    {
        var cfg = Settings();
        var mail = new Capture(cfg);
        using var app = new DentalApiFactory
        {
            CustomizeServices = services =>
            {
                services.RemoveAll<EmailService>();
                services.AddSingleton<EmailService>(mail);
                services.AddScoped<IRegistrationConfirmationSink, EmailRegistrationConfirmationSink>();
                services.AddSingleton<IRegistrationAdmissionPolicy>(new MobileFunctionalRegistrationAdmission(cfg));
            }
        };
        using var client = app.CreateTestClient();
        await app.SeedAsync();
        mail.OnConfirmation = async () =>
        {
            using var scope = app.Services.CreateScope();
            var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
            var account = await db.Users.AsNoTracking().SingleAsync(x => x.Email == Allowed && x.ClinicId == 1);
            Assert.True(account.IsActive);
            Assert.True(account.IsEmailVerified);
            mail.ObservedCommittedAccount = true;
            if (failConfirmation) throw new InvalidOperationException("Synthetic SMTP rejection");
        };
        await using (var scope = app.Services.CreateAsyncScope())
        {
            // Clinic IDs are synthetic and always explicit about the provider fixture being used.
            var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
            db.Clinics.Add(new DentalApi.Models.Clinic { Id = 1, Name = "Mobile isolated fixture" });
            await db.SaveChangesAsync();
        }
        const string password = "only isolated fixture password";
        using var registration = await client.PostAsJsonAsync("/api/Auth/register", new
        {
            clinicId = 1, fullName = "Synthetic Mobile", email = Allowed, password, verificationMethod = "email"
        });
        Assert.Equal(HttpStatusCode.OK, registration.StatusCode);
        var receipt = await registration.Content.ReadFromJsonAsync<JsonElement>();
        Assert.False(receipt.TryGetProperty("code", out _));
        var otp = Assert.Single(mail.Messages);
        Assert.Equal("SuvdDent | Бүртгэл баталгаажуулах код", otp.Subject);
        var code = Regex.Match(otp.TextBody!, "Таны баталгаажуулах код: ([0-9]{6})").Groups[1].Value;
        Assert.Matches("^[0-9]{6}$", code);
        var confirmationRequest = new
        {
            userId = receipt.GetProperty("userId").GetInt32(),
            registrationToken = receipt.GetProperty("registrationToken").GetString(), code
        };

        using var confirmed = await client.PostAsJsonAsync("/api/Auth/verify", confirmationRequest);
        Assert.Equal(HttpStatusCode.OK, confirmed.StatusCode);
        using var replay = await client.PostAsJsonAsync("/api/Auth/verify", confirmationRequest);
        Assert.Equal(HttpStatusCode.BadRequest, replay.StatusCode);
        using var login = await client.PostAsJsonAsync("/api/Auth/login",
            new { clinicId = 1, identifier = Allowed, password });
        Assert.Equal(HttpStatusCode.OK, login.StatusCode);
        Assert.True(mail.ObservedCommittedAccount);
        Assert.Equal(2, mail.Messages.Count);
        var confirmation = mail.Messages.Last();
        Assert.Equal("SuvdDent | Бүртгэл амжилттай баталгаажлаа", confirmation.Subject);
        Assert.Equal(Allowed, Assert.Single(confirmation.To.Mailboxes).Address);
        Assert.StartsWith("registration-confirmed-1-", confirmation.MessageId);
        Assert.DoesNotContain(password, confirmation.TextBody);
    }

    private sealed class Capture(IConfiguration config) : EmailService(config)
    {
        public ConcurrentQueue<MimeMessage> Messages { get; } = new();
        public Func<Task>? OnConfirmation { get; set; }
        public bool ObservedCommittedAccount { get; set; }

        protected override async Task TransmitAsync(MimeMessage message, string host, int port,
            SecureSocketOptions security, string username, string password, CancellationToken cancellationToken)
        {
            Assert.Equal("smtp.gmail.com", host);
            Assert.Equal(587, port);
            Assert.Equal(SecureSocketOptions.StartTls, security);
            Messages.Enqueue(message);
            if (message.Subject?.Contains("амжилттай баталгаажлаа", StringComparison.Ordinal) == true &&
                OnConfirmation is { } confirming) await confirming();
        }
    }
}
