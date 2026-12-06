using DentalApi.Services;
using Npgsql;
using Xunit;

namespace DentalApi.IntegrationTests;

public sealed class CloudDemoHostTests
{
    [Fact]
    public void Internal_render_database_url_is_exact_and_requires_encryption()
    {
        var parsed = new NpgsqlConnectionStringBuilder(CloudDemoHost.ParseDatabaseUrl(
            "postgresql://synthetic:example%3Asecret@dpg-synthetic001-a:5432/suvddent_cloud_demo"));
        Assert.Equal("dpg-synthetic001-a", parsed.Host);
        Assert.Equal("suvddent_cloud_demo", parsed.Database);
        Assert.Equal("example:secret", parsed.Password);
        Assert.Equal(SslMode.Require, parsed.SslMode);
        Assert.Equal("public", parsed.SearchPath);
    }

    [Theory]
    [InlineData("ep-synthetic-123456.eu-central-1.aws.neon.tech")]
    [InlineData("ep-synthetic-123456.c-2.us-east-2.aws.neon.tech")]
    public void Direct_neon_enforces_server_identity_and_preserves_channel_binding(string host)
    {
        var parsed = new NpgsqlConnectionStringBuilder(CloudDemoHost.ParseDatabaseUrl(
            $"postgresql://synthetic:example%3Asecret@{host}/suvddent_cloud_demo?sslmode=require&channel_binding=require"));
        Assert.Equal(host, parsed.Host);
        Assert.Equal(SslMode.VerifyFull, parsed.SslMode);
        Assert.Equal(ChannelBinding.Require, parsed.ChannelBinding);
    }

    [Theory]
    [InlineData(null)]
    [InlineData("postgresql://test:secret@localhost/suvddent_cloud_demo")]
    [InlineData("postgresql://test:secret@dpg-synthetic001-a.oregon-postgres.render.com/suvddent_cloud_demo")]
    [InlineData("postgresql://test:secret@dpg-synthetic001-a/clinic_production")]
    [InlineData("postgresql://test:secret@dpg-synthetic001-a/suvddent_cloud_demo?sslmode=disable")]
    [InlineData("postgresql://test@dpg-synthetic001-a/suvddent_cloud_demo")]
    [InlineData("postgresql://test:secret@ep-synthetic-pooler.eu-central-1.aws.neon.tech/suvddent_cloud_demo?sslmode=require")]
    [InlineData("postgresql://test:secret@ep-synthetic.eu-central-1.aws.neon.tech.evil.invalid/suvddent_cloud_demo")]
    [InlineData("postgresql://test:secret@ep-synthetic.eu-central-1.aws.neon.tech/suvddent_cloud_demo?sslmode=disable")]
    [InlineData("postgresql://test:secret@ep-synthetic.eu-central-1.aws.neon.tech/suvddent_cloud_demo?sslmode=require&sslmode=verify-full")]
    public void Rejects_non_demo_and_unapproved_targets(string? input)
    {
        var exception = Assert.Throws<CloudDemoFailure>(() => CloudDemoHost.ParseDatabaseUrl(input));
        Assert.DoesNotContain(":secret", exception.Message);
    }

    [Fact]
    public void Outgoing_allowlist_checks_entire_addresses()
    {
        const string allowed = "owner@example.invalid;teacher@example.invalid";
        Assert.True(MobileFunctionalMail.PermitsRecipient(allowed, "Teacher@example.invalid"));
        Assert.False(MobileFunctionalMail.PermitsRecipient(allowed, "other@example.invalid"));
        Assert.False(MobileFunctionalMail.PermitsRecipient(allowed, "evilteacher@example.invalid"));
    }

    [Fact]
    public void Preview_public_email_opt_in_must_be_exact()
    {
        const string approval = "ENABLE_PUBLIC_EMAIL_REGISTRATION_PREVIEW_ONLY";
        Assert.Null(CloudDemoHost.ParseRecipients(approval));
        Assert.True(MobileFunctionalMail.PermitsRecipient(
            CloudDemoHost.ParseRecipients(approval), "new-patient@example.com"));

        // No accidental public mode from a missing, misspelled or mixed setting.
        foreach (var raw in new string?[] { null, "", " ", approval + " ", approval.ToLowerInvariant(),
                     "owner@example.com;" + approval })
        {
            Assert.Throws<CloudDemoFailure>(() => CloudDemoHost.ParseRecipients(raw));
        }
    }

    [Fact]
    public void Preview_allowlist_stays_enforced_by_default()
    {
        const string raw = "owner@example.com;teacher@example.com";
        var allowlist = CloudDemoHost.ParseRecipients(raw);
        Assert.Equal(raw, allowlist);
        Assert.True(MobileFunctionalMail.PermitsRecipient(allowlist, "Teacher@example.com"));
        Assert.False(MobileFunctionalMail.PermitsRecipient(allowlist, "outsider@example.com"));
    }

    [Fact]
    public void Preview_allowlist_rejects_invalid_and_more_than_ten_recipients()
    {
        Assert.Throws<CloudDemoFailure>(() => CloudDemoHost.ParseRecipients("not-an-address"));
        Assert.Throws<CloudDemoFailure>(() => CloudDemoHost.ParseRecipients(
            string.Join(';', Enumerable.Range(1, 11).Select(i => $"user{i}@example.com"))));
    }
}
