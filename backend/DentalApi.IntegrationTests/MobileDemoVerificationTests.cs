using DentalApi.SchoolFixture;
using Xunit;

namespace DentalApi.IntegrationTests;

public sealed class MobileDemoVerificationTests
{
    [Theory]
    [InlineData(null, "madeup@example.invalid", "email", 1, true)]
    [InlineData("00001234", "sample+other@example.invalid", "EMAIL", 1, true)]
    [InlineData(null, "person@gmail.com", "email", 1, false)]
    [InlineData(null, "person@example.invalid.example.org", "email", 1, false)]
    [InlineData("99110000", "madeup@example.invalid", "email", 1, false)]
    [InlineData(null, "madeup@example.invalid", "sms", 1, false)]
    [InlineData(null, "madeup@example.invalid", null, 1, false)]
    [InlineData(null, "madeup@example.invalid", "email", 2, false)]
    public void Demo_only_accepts_synthetic_contacts_via_the_email_registration_policy(
        string? phone, string? email, string? method, int clinic, bool expected) =>
        Assert.Equal(expected, new MobileDemoRegistrationAdmission().Permits(phone, email, method, clinic));

    [Fact]
    public async Task MobileDemoSink_accepts_only_synthetic_registration_and_never_appointment_email()
    {
        var sink = new MobileDemoEmailSink();
        var code = new MobileDemoCodeGenerator().GenerateCode();
        Assert.Equal(MobileDemoRegistrationAdmission.Code, code);
        await sink.SendAsync("synthetic@example.invalid", "SuvdDent | Бүртгэл баталгаажуулах код",
            $"Таны баталгаажуулах код: {code}\n\nТуршилт");
        await Assert.ThrowsAsync<InvalidOperationException>(async () =>
            await sink.SendAsync("person@gmail.com", "SuvdDent | Бүртгэл баталгаажуулах код",
                $"Таны баталгаажуулах код: {code}\n\nТуршилт"));
        await Assert.ThrowsAsync<InvalidOperationException>(async () =>
            await sink.SendAlternativeAsync("synthetic@example.invalid", "Appointment", "Text",
                "<p>HTML</p>", "fake@example.invalid", default));
    }
}
