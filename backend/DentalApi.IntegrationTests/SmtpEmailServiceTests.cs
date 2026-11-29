using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.RegularExpressions;
using DentalApi.Services;
using MailKit.Security;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;
using MimeKit;
using Xunit;

namespace DentalApi.IntegrationTests;

public sealed class SmtpEmailServiceTests
{
    private sealed class CapturingEmailService(IConfiguration config) : EmailService(config)
    {
        internal List<(MimeMessage Message, int Port, SecureSocketOptions Security)> Sent { get; } = [];

        protected override Task TransmitAsync(MimeMessage message, string host, int port,
            SecureSocketOptions security, string username, string password, CancellationToken cancellationToken)
        {
            cancellationToken.ThrowIfCancellationRequested();
            Assert.Equal("smtp.synthetic.test", host);
            Assert.Equal("synthetic-smtp-user", username);
            Assert.Equal("synthetic-smtp-password", password);
            Sent.Add((message, port, security));
            return Task.CompletedTask;
        }
    }

    private static IConfiguration Settings(int port, string host = "smtp.synthetic.test",
        string password = "synthetic-smtp-password") =>
        new ConfigurationBuilder().AddInMemoryCollection(new Dictionary<string, string?>
        {
            ["Email:Host"] = host, ["Email:Port"] = port.ToString(),
            ["Email:Username"] = "synthetic-smtp-user", ["Email:Password"] = password,
            ["Email:From"] = "SuvdDent <sender@synthetic.test>",
            ["AppointmentEmail:Enabled"] = "true"
        }).Build();

    [Fact]
    public async Task Verification_and_appointment_messages_use_required_tls_and_distinct_mime()
    {
        const int port = 587;
        const SecureSocketOptions expected = SecureSocketOptions.StartTls;
        var config = Settings(port);
        var mail = new CapturingEmailService(config);
        Assert.True(mail.IsAvailable);
        const string recipient = "patient@synthetic.test";
        await mail.SendAsync(recipient, "SuvdDent | Баталгаажуулах код", "Таны баталгаажуулах код: 123456",
            "synthetic-otp@notifications.nexora.invalid");

        var appointment = new NotificationEmailSender(mail, config);
        await appointment.SendAsync(recipient,
            new("SuvdDent | Цаг баталгаажлаа", "Synthetic appointment", "<p>Synthetic appointment</p>"),
            "synthetic-appointment", default);

        Assert.Collection(mail.Sent,
            otp =>
            {
                Assert.Equal((port, expected), (otp.Port, otp.Security));
                Assert.Equal(recipient, Assert.Single(otp.Message.To.Mailboxes).Address);
                Assert.Equal("synthetic-otp@notifications.nexora.invalid", otp.Message.MessageId);
                Assert.Equal("Таны баталгаажуулах код: 123456", otp.Message.TextBody);
                Assert.Null(otp.Message.HtmlBody);
                Assert.IsType<TextPart>(otp.Message.Body);
            },
            booking =>
            {
                Assert.Equal((port, expected), (booking.Port, booking.Security));
                Assert.Equal(recipient, Assert.Single(booking.Message.To.Mailboxes).Address);
                Assert.Equal("synthetic-appointment@notifications.nexora.invalid", booking.Message.MessageId);
                Assert.Equal("Synthetic appointment", booking.Message.TextBody);
                Assert.Equal("<p>Synthetic appointment</p>", booking.Message.HtmlBody);
                Assert.IsType<MultipartAlternative>(booking.Message.Body);
            });
    }

    [Fact]
    public async Task Registration_email_otp_uses_configured_smtp_and_activates_only_the_registered_account()
    {
        var capture = new CapturingEmailService(Settings(587));
        using var app = new DentalApiFactory
        {
            CustomizeServices = services =>
            {
                services.RemoveAll<EmailService>();
                services.AddSingleton<EmailService>(capture);
            }
        };
        using var client = app.CreateTestClient();
        await app.SeedAsync();
        var beforeOtherClinic = await app.SnapshotBAsync();
        const string recipient = "new-patient@synthetic.test";
        using var registration = await client.PostAsJsonAsync("/api/Auth/register", new
        {
            fullName = "Synthetic Patient",
            email = recipient,
            password = DentalApiFactory.Password,
            clinicId = 101,
            verificationMethod = "email"
        });
        Assert.Equal(HttpStatusCode.OK, registration.StatusCode);
        using var json = JsonDocument.Parse(await registration.Content.ReadAsStringAsync());
        Assert.False(json.RootElement.TryGetProperty("code", out _));
        var userId = json.RootElement.GetProperty("userId").GetInt32();
        var registrationToken = json.RootElement.GetProperty("registrationToken").GetString();

        var captured = Assert.Single(capture.Sent);
        Assert.Equal(SecureSocketOptions.StartTls, captured.Security);
        Assert.Equal(recipient, Assert.Single(captured.Message.To.Mailboxes).Address);
        Assert.Equal("SuvdDent | Бүртгэл баталгаажуулах код", captured.Message.Subject);
        var code = Regex.Match(captured.Message.TextBody!, "Таны баталгаажуулах код: ([0-9]{6})").Groups[1].Value;
        Assert.Matches("^[0-9]{6}$", code);

        using var wrongAccount = await client.PostAsJsonAsync("/api/Auth/verify",
            new { userId = 12, registrationToken, code });
        Assert.Equal(HttpStatusCode.BadRequest, wrongAccount.StatusCode);

        using var verified = await client.PostAsJsonAsync("/api/Auth/verify", new { userId, registrationToken, code });
        Assert.Equal(HttpStatusCode.OK, verified.StatusCode);

        using var login = await client.PostAsJsonAsync("/api/Auth/login", new
        {
            identifier = recipient, password = DentalApiFactory.Password, clinicId = 101
        });
        Assert.Equal(HttpStatusCode.OK, login.StatusCode);
        Assert.Equal(beforeOtherClinic, await app.SnapshotBAsync());
        Assert.Single(capture.Sent);
    }

    [Theory]
    [InlineData(587, "smtp.example.invalid", "synthetic-smtp-password")]
    [InlineData(587, "smtp.synthetic.test", "SET_VIA_ENVIRONMENT")]
    [InlineData(587, "https://smtp.synthetic.test", "synthetic-smtp-password")]
    [InlineData(0, "smtp.synthetic.test", "synthetic-smtp-password")]
    public async Task Bad_or_placeholder_settings_never_reach_transport(int port, string host, string password)
    {
        var mail = new CapturingEmailService(Settings(port, host, password));
        Assert.False(mail.IsAvailable);
        await Assert.ThrowsAsync<InvalidOperationException>(() =>
            mail.SendAsync("patient@synthetic.test", "Synthetic", "Synthetic"));
        Assert.Empty(mail.Sent);
    }
}
