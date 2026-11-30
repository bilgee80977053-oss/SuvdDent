using System.Net;
using System.Text;
using System.Text.Json;
using DentalApi.Services;
using Microsoft.AspNetCore.WebUtilities;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Logging.Abstractions;
using MimeKit;
using Xunit;

namespace DentalApi.IntegrationTests;

public sealed class GmailApiEmailTests
{
    [Fact]
    public async Task Gmail_uses_fixed_https_refresh_and_send_endpoints_and_reuses_the_bearer()
    {
        var cfg = Settings();
        using var handler = new Capture();
        using var session = new GmailApiSession(new ClientFactory(handler), TimeProvider.System, NullLogger<GmailApiSession>.Instance);
        var email = new GmailApiEmailService(cfg, session);
        Assert.True(email.IsAvailable);
        await email.SendAsync("otp@example.invalid", "Монгол баталгаажуулалт", "Туршилтын код: 123456",
            "otp-synthetic@notifications.example.invalid");
        await email.SendAlternativeAsync("booking@example.invalid", "Таны захиалга", "Plain",
            "<p>HTML</p>", "booking-synthetic@notifications.example.invalid", default);

        Assert.Equal(1, handler.TokenRequests);
        Assert.Equal(2, handler.SendRequests);
        Assert.Collection(handler.Messages, otp =>
        {
            Assert.Equal("otp@example.invalid", Assert.Single(otp.To.Mailboxes).Address);
            Assert.Equal("sender@example.invalid", Assert.Single(otp.From.Mailboxes).Address);
            Assert.Equal("Монгол баталгаажуулалт", otp.Subject);
            Assert.Equal("otp-synthetic@notifications.example.invalid", otp.MessageId);
            Assert.Equal("Туршилтын код: 123456", otp.TextBody?.TrimEnd('\r', '\n'));
            Assert.Null(otp.HtmlBody);
        }, booking =>
        {
            Assert.Equal("booking@example.invalid", Assert.Single(booking.To.Mailboxes).Address);
            Assert.Equal("booking-synthetic@notifications.example.invalid", booking.MessageId);
            Assert.Equal("Plain", booking.TextBody?.TrimEnd('\r', '\n'));
            Assert.Equal("<p>HTML</p>", booking.HtmlBody?.TrimEnd('\r', '\n'));
        });
    }

    [Fact]
    public async Task Gmail_refusal_is_not_retried_or_disclosed_and_401_clears_cache_for_next_call()
    {
        using var handler = new Capture { SendStatus = HttpStatusCode.Unauthorized };
        using var session = new GmailApiSession(new ClientFactory(handler), TimeProvider.System, NullLogger<GmailApiSession>.Instance);
        var email = new GmailApiEmailService(Settings(), session);
        var error = await Assert.ThrowsAsync<InvalidOperationException>(() =>
            email.SendAsync("test@example.invalid", "Synthetic", "Test"));
        Assert.DoesNotContain("private-provider-body", error.ToString());
        Assert.Equal(1, handler.TokenRequests);
        Assert.Equal(1, handler.SendRequests);
        handler.SendStatus = HttpStatusCode.OK;
        await email.SendAsync("test@example.invalid", "Retry by caller", "Test");
        Assert.Equal(2, handler.TokenRequests);
        Assert.Equal(2, handler.SendRequests);
    }

    [Fact]
    public async Task Failed_or_malformed_OAuth_response_cannot_attempt_any_send()
    {
        using var handler = new Capture { TokenStatus = HttpStatusCode.BadRequest };
        using var session = new GmailApiSession(new ClientFactory(handler), TimeProvider.System, NullLogger<GmailApiSession>.Instance);
        var email = new GmailApiEmailService(Settings(), session);
        var error = await Assert.ThrowsAsync<InvalidOperationException>(() =>
            email.SendAsync("test@example.invalid", "Synthetic", "Test"));
        Assert.DoesNotContain("private-provider-body", error.ToString());
        handler.TokenStatus = HttpStatusCode.OK;
        handler.TokenJson = "{\"access_token\":";
        await Assert.ThrowsAsync<InvalidOperationException>(() =>
            email.SendAsync("test@example.invalid", "Synthetic", "Test"));
        Assert.Equal(2, handler.TokenRequests);
        Assert.Equal(0, handler.SendRequests);
    }

    [Theory]
    [InlineData("invalid_grant", "invalid_grant")]
    [InlineData("invalid_client", "invalid_client")]
    [InlineData("private-provider-body", "unclassified")]
    public async Task Refresh_diagnostics_only_log_a_fixed_category_and_status(string providerError, string expected)
    {
        var log = new SafeLog();
        using var handler = new Capture
        {
            TokenStatus = HttpStatusCode.BadRequest,
            TokenErrorJson = JsonSerializer.Serialize(new { error = providerError, error_description = "private-description" })
        };
        using var session = new GmailApiSession(new ClientFactory(handler), TimeProvider.System, log);
        var email = new GmailApiEmailService(Settings(), session);
        await Assert.ThrowsAsync<InvalidOperationException>(() => email.SendAsync("otp@example.invalid", "Test", "123456"));
        Assert.Equal(0, handler.SendRequests);
        var entry = Assert.Single(log.Entries);
        Assert.Equal(8801, entry.Id);
        Assert.Contains("HTTP 400; category " + expected, entry.Message);
        Assert.DoesNotContain("private-", entry.Message);
        Assert.DoesNotContain("123456", entry.Message);
        Assert.DoesNotContain("example.invalid", entry.Message);
    }

    [Fact]
    public async Task Send_diagnostic_is_distinct_from_OAuth_and_does_not_log_response_body()
    {
        var log = new SafeLog();
        using var handler = new Capture { SendStatus = HttpStatusCode.Forbidden };
        using var session = new GmailApiSession(new ClientFactory(handler), TimeProvider.System, log);
        var email = new GmailApiEmailService(Settings(), session);
        await Assert.ThrowsAsync<InvalidOperationException>(() => email.SendAsync("otp@example.invalid", "Test", "123456"));
        var entry = Assert.Single(log.Entries);
        Assert.Equal(8802, entry.Id);
        Assert.Contains("HTTP 403", entry.Message);
        Assert.DoesNotContain("private-provider-body", entry.Message);
        Assert.DoesNotContain("example.invalid", entry.Message);
        Assert.DoesNotContain("123456", entry.Message);
    }

    private sealed class SafeLog : ILogger<GmailApiSession>
    {
        internal List<(int Id, string Message)> Entries { get; } = [];
        public IDisposable? BeginScope<TState>(TState state) where TState : notnull => null;
        public bool IsEnabled(LogLevel logLevel) => true;
        public void Log<TState>(LogLevel logLevel, EventId eventId, TState state, Exception? exception,
            Func<TState, Exception?, string> formatter)
        {
            Assert.Null(exception);
            Entries.Add((eventId.Id, formatter(state, exception)));
        }
    }

    [Fact]
    public void Gmail_cloud_startup_validates_without_smtp_and_rejects_mismatched_from_or_placeholders()
    {
        StartupConfigurationValidator.Validate(Settings(), "Production");
        Assert.False(GmailApiSettings.TryRead(Settings(from: "wrong@example.invalid"), out _));
        Assert.False(GmailApiSettings.TryRead(Settings(refresh: "SET_VIA_ENVIRONMENT"), out _));
        Assert.True(GmailApiSettings.TryRead(Settings(from: "SuvdDent <sender@example.invalid>"), out _));
        Assert.False(ClinicEmailRegistration.UsesGmail(new ConfigurationBuilder().Build()));
    }

    [Fact]
    public void Dependency_registration_selects_explicit_Gmail_and_defaults_to_unchanged_SMTP()
    {
        static EmailService Resolve(IConfiguration configuration, out ServiceProvider services, out IServiceScope scope)
        {
            services = new ServiceCollection().AddSingleton<IConfiguration>(configuration).AddSingleton(TimeProvider.System)
                .AddConfiguredClinicEmail(configuration).BuildServiceProvider();
            scope = services.CreateScope();
            return scope.ServiceProvider.GetRequiredService<EmailService>();
        }

        var gmail = Resolve(Settings(), out var gmailServices, out var gmailScope);
        using (gmailServices)
        using (gmailScope)
        {
            Assert.IsType<GmailApiEmailService>(gmail);
            Assert.True(gmail.IsAvailable);
        }
        var smtp = Resolve(new ConfigurationBuilder().Build(), out var smtpServices, out var smtpScope);
        using (smtpServices)
        using (smtpScope)
        {
            Assert.IsType<EmailService>(smtp);
            Assert.False(smtp.IsAvailable);
        }
    }

    private static IConfiguration Settings(string? from = null, string refresh = "synthetic-refresh") =>
        new ConfigurationBuilder().AddInMemoryCollection(new Dictionary<string, string?>
        {
            ["Email:Transport"] = "GmailApi",
            ["Email:GmailApi:ClientId"] = "synthetic-id",
            ["Email:GmailApi:ClientSecret"] = "synthetic-secret",
            ["Email:GmailApi:RefreshToken"] = refresh,
            ["Email:GmailApi:Sender"] = "sender@example.invalid",
            ["Email:From"] = from,
            ["Jwt:Key"] = new string('a', 48), ["Jwt:Issuer"] = "a", ["Jwt:Audience"] = "aa",
            ["PlatformJwt:Key"] = new string('b', 48), ["PlatformJwt:Issuer"] = "b", ["PlatformJwt:Audience"] = "bb",
            ["ConnectionStrings:Default"] = "Data Source=:memory:", ["AllowedHosts"] = "localhost"
        }).Build();

    private sealed class ClientFactory(Capture capture) : IHttpClientFactory
    {
        public HttpClient CreateClient(string name)
        {
            Assert.Equal(ClinicEmailRegistration.ClientName, name);
            return new HttpClient(capture, disposeHandler: false);
        }
    }

    private sealed class Capture : HttpMessageHandler
    {
        public int TokenRequests { get; private set; }
        public int SendRequests { get; private set; }
        public HttpStatusCode TokenStatus { get; set; } = HttpStatusCode.OK;
        public HttpStatusCode SendStatus { get; set; } = HttpStatusCode.OK;
        public string TokenJson { get; set; } =
            "{\"access_token\":\"synthetic-access\",\"token_type\":\"Bearer\",\"expires_in\":3600}";
        public string TokenErrorJson { get; set; } = "private-provider-body";
        public List<MimeMessage> Messages { get; } = [];

        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct)
        {
            Assert.Equal(HttpMethod.Post, request.Method);
            if (request.RequestUri!.AbsoluteUri == "https://oauth2.googleapis.com/token")
            {
                TokenRequests++;
                Assert.Null(request.Headers.Authorization);
                var fields = QueryHelpers.ParseQuery(await request.Content!.ReadAsStringAsync(ct));
                Assert.Equal("refresh_token", fields["grant_type"].ToString());
                Assert.Equal("synthetic-id", fields["client_id"].ToString());
                Assert.Equal("synthetic-secret", fields["client_secret"].ToString());
                Assert.Equal("synthetic-refresh", fields["refresh_token"].ToString());
                return JsonResponse(TokenStatus, TokenStatus == HttpStatusCode.OK ? TokenJson : TokenErrorJson);
            }

            Assert.Equal("https://gmail.googleapis.com/gmail/v1/users/me/messages/send", request.RequestUri.AbsoluteUri);
            Assert.Equal("Bearer", request.Headers.Authorization!.Scheme);
            Assert.Equal("synthetic-access", request.Headers.Authorization.Parameter);
            SendRequests++;
            using var value = JsonDocument.Parse(await request.Content!.ReadAsStringAsync(ct));
            var raw = value.RootElement.GetProperty("raw").GetString()!;
            Assert.DoesNotContain("=", raw);
            var decoded = WebEncoders.Base64UrlDecode(raw);
            Assert.Contains("\r\n\r\n", Encoding.UTF8.GetString(decoded));
            using var bytes = new MemoryStream(decoded);
            Messages.Add(await MimeMessage.LoadAsync(bytes, ct));
            return JsonResponse(SendStatus, SendStatus == HttpStatusCode.OK ? "{\"id\":\"synthetic\"}" : "private-provider-body");
        }

        private static HttpResponseMessage JsonResponse(HttpStatusCode status, string value) => new(status)
        {
            Content = new StringContent(value, Encoding.UTF8, "application/json")
        };
    }
}
