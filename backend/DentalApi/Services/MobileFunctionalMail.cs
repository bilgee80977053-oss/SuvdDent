using System.Net.Mail;

namespace DentalApi.Services;

internal static class MobileFunctionalMail
{
    internal const string AllowListKey = "Email:OutgoingRecipientAllowList";

    internal static Dictionary<string, string?> ReadEnvironment() => Settings(
        Environment.GetEnvironmentVariable("SUVD_MOBILE_GMAIL_USERNAME"),
        Environment.GetEnvironmentVariable("SUVD_MOBILE_GMAIL_APP_PASSWORD"),
        Environment.GetEnvironmentVariable("SUVD_MOBILE_GMAIL_FROM"),
        Environment.GetEnvironmentVariable("SUVD_MOBILE_ALLOWED_EMAIL"));

    internal static Dictionary<string, string?> Settings(string? username, string? password, string? from, string? recipients)
    {
        Dictionary<string, string?> mail;
        try
        {
            mail = FunctionalLocalHost.Settings(new ConfigurationBuilder().AddInMemoryCollection(
                new Dictionary<string, string?>
                {
                    ["Email:Username"] = username?.Trim(),
                    ["Email:Password"] = password,
                    ["Email:From"] = from?.Trim()
                }).Build());
        }
        catch (FunctionalLocalFailure)
        {
            throw new FunctionalLocalFailure(
                "[GMAIL_CONFIG] The launcher must provide a valid Gmail SMTP username and app password.");
        }

        if (!string.IsNullOrWhiteSpace(recipients))
        {
            var address = recipients.Trim();
            if (!MailAddress.TryCreate(address, out var parsed) ||
                !string.Equals(parsed.Address, address, StringComparison.OrdinalIgnoreCase))
                throw new FunctionalLocalFailure("[GMAIL_CONFIG] The optional allowed recipient is invalid.");
            mail[AllowListKey] = address;
        }
        return mail;
    }

    internal static bool PermitsRecipient(string? allowed, string address) =>
        allowed is null || allowed.Split(';', StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries)
            .Contains(address, StringComparer.OrdinalIgnoreCase);

}

internal sealed class MobileFunctionalRegistrationAdmission(IConfiguration config) : IRegistrationAdmissionPolicy
{
    public string RejectionMessage => "Зөвшөөрөгдсөн имэйлээр бүртгүүлнэ үү.";

    public bool Permits(string? phone, string? email, string? verificationMethod, int clinicId) =>
        clinicId == 1 && !string.IsNullOrEmpty(email) &&
        string.Equals(verificationMethod?.Trim(), "email", StringComparison.OrdinalIgnoreCase) &&
        MobileFunctionalMail.PermitsRecipient(config[MobileFunctionalMail.AllowListKey], email);
}

public interface IRegistrationConfirmationSink
{
    Task SendAsync(string verifiedEmail, string key, CancellationToken ct);
}

internal sealed class EmailRegistrationConfirmationSink(EmailService email) : IRegistrationConfirmationSink
{
    public Task SendAsync(string verifiedEmail, string key, CancellationToken ct) =>
        email.SendAsync(verifiedEmail, "SuvdDent | Бүртгэл амжилттай баталгаажлаа",
            "Таны SuvdDent бүртгэл имэйлээр баталгаажсан. Апп руу нэвтэрч цагаа захиалаарай.\n\n" +
            "Хэрэв та бүртгүүлээгүй бол энэ имэйлийг алгасна уу.",
            key + "@notifications.nexora.invalid", ct);
}
