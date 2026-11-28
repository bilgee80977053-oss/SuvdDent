
using MailKit.Net.Smtp;
using MailKit.Security;
using MimeKit;

namespace DentalApi.Services;

public class EmailService(IConfiguration config)
{
    public virtual bool IsAvailable =>
        !string.IsNullOrWhiteSpace(config["Email:Host"]) &&
        int.TryParse(config["Email:Port"], out var port) && port is > 0 and <= 65535 &&
        !string.IsNullOrWhiteSpace(config["Email:From"]) &&
        !string.IsNullOrWhiteSpace(config["Email:Username"]) &&
        !string.IsNullOrWhiteSpace(config["Email:Password"]);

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

    private async Task SendCoreAsync(string toEmail, string subject, MimeEntity body,
        string? messageId, CancellationToken cancellationToken)
    {
        var message = new MimeMessage();

        message.From.Add(
            MailboxAddress.Parse(config["Email:From"]!));

        message.To.Add(
            MailboxAddress.Parse(toEmail));

        message.Subject = subject;
        if (messageId is not null) message.MessageId = messageId;

        message.Body = body;

        using var client = new SmtpClient { Timeout = 15000 };

        await client.ConnectAsync(
            config["Email:Host"]!,
            int.Parse(config["Email:Port"]!),
            SecureSocketOptions.StartTls, cancellationToken);

        await client.AuthenticateAsync(
            config["Email:Username"]!,
            config["Email:Password"]!, cancellationToken);

        await client.SendAsync(message, cancellationToken);
        // SendAsync already received SMTP acceptance. A failed QUIT must not cause replay.
        try { await client.DisconnectAsync(true, cancellationToken); }
        catch (Exception) { }
    }
}
