using System.Text.RegularExpressions;
using DentalApi.Services;
using Microsoft.Extensions.Configuration;

namespace DentalApi.SchoolFixture;

internal sealed class MobileDemoRegistrationAdmission : IRegistrationAdmissionPolicy
{
    internal const string Code = "628374";

    public string RejectionMessage =>
        "Туршилтад @example.invalid хаяг ашиглана уу. Утас хоосон эсвэл 0000-ээр эхэлсэн 8 цифр байна.";

    public bool Permits(string? phone, string? email, string? verificationMethod, int clinicId) =>
        clinicId == 1 &&
        string.Equals(verificationMethod?.Trim(), "email", StringComparison.OrdinalIgnoreCase) &&
        IsDemoEmail(email) &&
        (string.IsNullOrEmpty(phone) || Regex.IsMatch(phone, @"\A0000[0-9]{4}\z"));

    internal static bool IsDemoEmail(string? email) =>
        email is { Length: <= 100 } &&
        Regex.IsMatch(email, @"\A[a-z0-9][a-z0-9._+-]*@example\.invalid\z",
            RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
}

// Known public-to-invitees code is useful only against this disposable synthetic
// fixture and an opaque pending registration token. The normal API remains random.
internal sealed class MobileDemoCodeGenerator : VerificationService
{
    public override string GenerateCode() => MobileDemoRegistrationAdmission.Code;
}

internal sealed class MobileDemoEmailSink() : EmailService(new ConfigurationBuilder().Build())
{
    public override bool IsAvailable => true;

    public override Task SendAsync(string toEmail, string subject, string body,
        string? messageId = null, CancellationToken cancellationToken = default)
    {
        cancellationToken.ThrowIfCancellationRequested();
        if (!MobileDemoRegistrationAdmission.IsDemoEmail(toEmail) ||
            !string.Equals(subject, "SuvdDent | Бүртгэл баталгаажуулах код", StringComparison.Ordinal) ||
            !body.Contains("Таны баталгаажуулах код: " + MobileDemoRegistrationAdmission.Code + "\n", StringComparison.Ordinal))
            throw new InvalidOperationException("The mobile demo accepts only synthetic registration codes.");
        return Task.CompletedTask; // No email, diagnostics, credentials, or codes leave the process.
    }

    public override Task SendAlternativeAsync(string toEmail, string subject, string text, string html,
        string messageId, CancellationToken cancellationToken) =>
        throw new InvalidOperationException("The mobile demo never sends appointment email.");
}
