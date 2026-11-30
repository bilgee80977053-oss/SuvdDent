using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using Microsoft.AspNetCore.WebUtilities;
using MimeKit;

namespace DentalApi.Services;

public static class ClinicEmailRegistration
{
    internal const string ClientName = "SuvdDentGmailApi";

    internal static bool UsesGmail(IConfiguration config)
    {
        var mode = config["Email:Transport"];
        if (string.IsNullOrWhiteSpace(mode) || mode.Equals("Smtp", StringComparison.OrdinalIgnoreCase)) return false;
        if (mode.Equals("GmailApi", StringComparison.OrdinalIgnoreCase)) return true;
        throw new InvalidOperationException("Email:Transport must be Smtp or GmailApi.");
    }

    public static IServiceCollection AddConfiguredClinicEmail(this IServiceCollection services, IConfiguration config)
    {
        if (!UsesGmail(config))
            return services.AddScoped<EmailService>();

        services.AddHttpClient(ClientName, client =>
        {
            client.Timeout = TimeSpan.FromSeconds(12);
            client.MaxResponseContentBufferSize = 64 * 1024;
        })
            .ConfigurePrimaryHttpMessageHandler(() => new SocketsHttpHandler { AllowAutoRedirect = false })
            .RemoveAllLoggers();
        services.AddSingleton<GmailApiSession>();
        services.AddScoped<EmailService, GmailApiEmailService>();
        return services;
    }
}

internal sealed class GmailApiSettings
{
    internal string ClientId { get; private init; } = "";
    internal string ClientSecret { get; private init; } = "";
    internal string RefreshToken { get; private init; } = "";
    internal string Sender { get; private init; } = "";

    internal static bool TryRead(IConfiguration config, out GmailApiSettings? settings)
    {
        settings = null;
        var id = config["Email:GmailApi:ClientId"];
        var secret = config["Email:GmailApi:ClientSecret"];
        var refresh = config["Email:GmailApi:RefreshToken"];
        var sender = config["Email:GmailApi:Sender"];
        var from = config["Email:From"];
        if (!Usable(id, 1024) || !Usable(secret, 1024) || !Usable(refresh, 8192) ||
            string.IsNullOrWhiteSpace(sender) || sender.Length > 320 ||
            !MailboxAddress.TryParse(sender, out var mailbox) ||
            !string.Equals(mailbox.Address, sender, StringComparison.OrdinalIgnoreCase))
            return false;

        if (!string.IsNullOrWhiteSpace(from) &&
            (!MailboxAddress.TryParse(from, out var configured) ||
             !string.Equals(configured.Address, mailbox.Address, StringComparison.OrdinalIgnoreCase)))
            return false;

        settings = new GmailApiSettings { ClientId = id!, ClientSecret = secret!, RefreshToken = refresh!, Sender = string.IsNullOrWhiteSpace(from) ? sender : from };
        return true;
    }

    private static bool Usable(string? value, int maximum) =>
        !string.IsNullOrWhiteSpace(value) && value.Length <= maximum &&
        !value.StartsWith("SET_VIA_", StringComparison.OrdinalIgnoreCase) &&
        !value.Any(character => char.IsWhiteSpace(character) || char.IsControl(character));
}

internal sealed class GmailApiEmailService(IConfiguration config, GmailApiSession session) : EmailService(config)
{
    private readonly GmailApiSettings? settings = GmailApiSettings.TryRead(config, out var value) ? value : null;

    public override bool IsAvailable => settings is not null;
    protected override string SenderAddress => settings!.Sender;
    protected override Task SendMimeAsync(MimeMessage message, CancellationToken cancellationToken) =>
        session.SendAsync(settings!, message, cancellationToken);
}

internal sealed class GmailApiSession(IHttpClientFactory clients, TimeProvider clock, ILogger<GmailApiSession> logger) : IDisposable
{
    private static readonly Uri TokenEndpoint = new("https://oauth2.googleapis.com/token");
    private static readonly Uri SendEndpoint = new("https://gmail.googleapis.com/gmail/v1/users/me/messages/send");
    private readonly SemaphoreSlim refresh = new(1);
    private Token? cached;

    internal async Task SendAsync(GmailApiSettings settings, MimeMessage message, CancellationToken ct)
    {
        using var client = clients.CreateClient(ClinicEmailRegistration.ClientName);
        var token = await AccessAsync(settings, client, ct);
        using var bytes = new MemoryStream();
        var format = FormatOptions.Default.Clone();
        format.NewLineFormat = NewLineFormat.Dos;
        await message.WriteToAsync(format, bytes, ct);
        using var request = new HttpRequestMessage(HttpMethod.Post, SendEndpoint)
        {
            Content = JsonContent.Create(new { raw = WebEncoders.Base64UrlEncode(bytes.ToArray()) })
        };
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", token.Value);
        using var response = await client.SendAsync(request, ct);
        if (response.StatusCode == HttpStatusCode.Unauthorized)
            Interlocked.CompareExchange(ref cached, null, token);
        // Do not retry a send in the HTTP transport: queue ownership and retries
        // remain the existing job's responsibility. Never report provider bodies.
        if (!response.IsSuccessStatusCode)
        {
            logger.LogWarning(new EventId(8802, "GmailSendRejected"),
                "Gmail send rejected (HTTP {StatusCode}).", (int)response.StatusCode);
            throw new InvalidOperationException("Gmail API did not accept the message.");
        }
    }

    private async Task<Token> AccessAsync(GmailApiSettings settings, HttpClient client, CancellationToken ct)
    {
        if (Current(settings) is { } existing) return existing;
        await refresh.WaitAsync(ct);
        try
        {
            if (Current(settings) is { } raced) return raced;
            using var input = new FormUrlEncodedContent(new Dictionary<string, string>
            {
                ["grant_type"] = "refresh_token", ["client_id"] = settings.ClientId,
                ["client_secret"] = settings.ClientSecret, ["refresh_token"] = settings.RefreshToken
            });
            using var response = await client.PostAsync(TokenEndpoint, input, ct);
            if (!response.IsSuccessStatusCode)
            {
                var category = await ReadOAuthErrorCategoryAsync(response, ct);
                logger.LogWarning(new EventId(8801, "GmailRefreshRejected"),
                    "Gmail OAuth refresh rejected (HTTP {StatusCode}; category {OAuthCategory}).",
                    (int)response.StatusCode, category);
                throw new InvalidOperationException("Gmail authorization was unavailable.");
            }
            try
            {
                using var json = await response.Content.ReadFromJsonAsync<JsonDocument>(cancellationToken: ct);
                var root = json?.RootElement ?? default;
                if (root.ValueKind != JsonValueKind.Object ||
                    !root.TryGetProperty("access_token", out var value) || value.ValueKind != JsonValueKind.String ||
                    value.GetString() is not { Length: > 0 and <= 8192 } access ||
                    access.Any(character => !char.IsAsciiLetterOrDigit(character) && character is not ('.' or '_' or '-' or '~' or '+' or '/' or '=')) ||
                    !root.TryGetProperty("token_type", out var type) || type.ValueKind != JsonValueKind.String ||
                    !string.Equals(type.GetString(), "Bearer", StringComparison.OrdinalIgnoreCase) ||
                    !root.TryGetProperty("expires_in", out var lifetime) || lifetime.ValueKind != JsonValueKind.Number ||
                    !lifetime.TryGetInt32(out var seconds) || seconds <= 0)
                    throw new InvalidOperationException("Gmail returned invalid authorization data.");

                var token = new Token(access, clock.GetUtcNow().AddSeconds(Math.Clamp(seconds - 60, 0, 3540)), settings);
                Volatile.Write(ref cached, token);
                return token;
            }
            catch (JsonException)
            {
                throw new InvalidOperationException("Gmail returned invalid authorization data.");
            }
        }
        finally { refresh.Release(); }
    }

    private static async Task<string> ReadOAuthErrorCategoryAsync(HttpResponseMessage response, CancellationToken ct)
    {
        try
        {
            using var json = await response.Content.ReadFromJsonAsync<JsonDocument>(cancellationToken: ct);
            if (json?.RootElement is { ValueKind: JsonValueKind.Object } root &&
                root.TryGetProperty("error", out var error) && error.ValueKind == JsonValueKind.String)
            {
                // Return constants only. Never log provider error descriptions or arbitrary values.
                return error.GetString() switch
                {
                    "invalid_grant" => "invalid_grant",
                    "invalid_client" => "invalid_client",
                    "unauthorized_client" => "unauthorized_client",
                    "invalid_scope" => "invalid_scope",
                    "invalid_request" => "invalid_request",
                    _ => "unclassified"
                };
            }
        }
        catch (JsonException) { }
        catch (NotSupportedException) { }
        catch (InvalidOperationException) { }
        return "unclassified";
    }

    private Token? Current(GmailApiSettings settings)
    {
        var item = Volatile.Read(ref cached);
        return item is not null && item.ExpiresAt > clock.GetUtcNow() &&
            item.Settings.ClientId == settings.ClientId && item.Settings.ClientSecret == settings.ClientSecret &&
            item.Settings.RefreshToken == settings.RefreshToken ? item : null;
    }

    public void Dispose() => refresh.Dispose();

    private sealed class Token(string value, DateTimeOffset expiresAt, GmailApiSettings settings)
    {
        internal string Value { get; } = value;
        internal DateTimeOffset ExpiresAt { get; } = expiresAt;
        internal GmailApiSettings Settings { get; } = settings;
    }
}
