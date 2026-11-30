
using MailKit.Net.Smtp;
using MailKit.Security;
using MimeKit;

namespace DentalApi.Services;

public class EmailService(IConfiguration config)
{
    private static bool IsConfiguredValue(string? value) =>
        !string.IsNullOrWhiteSpace(value) &&
        !value.StartsWith("SET_VIA_", StringComparison.OrdinalIgnoreCase);

    public virtual bool IsAvailable =>
        config["Email:Host"] is { } host && IsConfiguredValue(host) &&
        !host.EndsWith(".invalid", StringComparison.OrdinalIgnoreCase) &&
        Uri.CheckHostName(host) != UriHostNameType.Unknown &&
        int.TryParse(config["Email:Port"], out var port) && port is > 0 and <= 65535 &&
        config["Email:From"] is { Length: > 0 } from && MailboxAddress.TryParse(from, out _) &&
        IsConfiguredValue(config["Email:Username"]) &&
        IsConfiguredValue(config["Email:Password"]);

    public virtual Task SendAsync(
        string toEmail,
        string subject,
        string body,
        string? messageId = null,
        CancellationToken cancellationToken = default)
    {
        return SendCoreAsync(toEmail, subject, new TextPart("plain") { Text = body }, messageId, cancellationToken);
    }

    public virtual Task SendAlternativeAsync(string toEmail, string subject, string text, string html,
        string messageId, CancellationToken cancellationToken)
    {
        var body = new MultipartAlternative
        {
            new TextPart("plain") { Text = text },
            new TextPart("html") { Text = html }
        };
        return SendCoreAsync(toEmail, subject, body, messageId, cancellationToken);
    }

    protected virtual string SenderAddress => config["Email:From"]!;

    private async Task SendCoreAsync(string toEmail, string subject, MimeEntity body,
        string? messageId, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        if (!IsAvailable)
            throw new InvalidOperationException("Email delivery is unavailable or not configured.");
        if (!MobileFunctionalMail.PermitsRecipient(config[MobileFunctionalMail.AllowListKey], toEmail))
            throw new InvalidOperationException("The configured mail recipient is not permitted.");

        var message = new MimeMessage();

        message.From.Add(
            MailboxAddress.Parse(SenderAddress));

        message.To.Add(
            MailboxAddress.Parse(toEmail));

        message.Subject = subject;
        if (messageId is not null) message.MessageId = messageId;

        message.Body = body;

        await SendMimeAsync(message, cancellationToken);
    }

    protected virtual Task SendMimeAsync(MimeMessage message, CancellationToken cancellationToken)
    {
        var port = int.Parse(config["Email:Port"]!, System.Globalization.CultureInfo.InvariantCulture);
        // Require the STARTTLS upgrade; never fall back to cleartext authentication.
        return TransmitAsync(message, config["Email:Host"]!, port, SecureSocketOptions.StartTls,
            config["Email:Username"]!, config["Email:Password"]!, cancellationToken);
    }

    protected virtual async Task TransmitAsync(MimeMessage message, string host, int port,
        SecureSocketOptions security, string username, string password, CancellationToken cancellationToken)
    {
        using var client = new SmtpClient { Timeout = 15000 };
        await client.ConnectAsync(host, port, security, cancellationToken);
        await client.AuthenticateAsync(username, password, cancellationToken);
        await client.SendAsync(message, cancellationToken);
        // SendAsync already received SMTP acceptance. A failed QUIT must not cause replay.
        try { await client.DisconnectAsync(true, cancellationToken); }
        catch (Exception) { }
    }
}
