using DentalApi.Data;
using DentalApi.Models;
using DentalApi.Services;
using Microsoft.Data.Sqlite;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Xunit;

namespace DentalApi.IntegrationTests;

public sealed class FunctionalLocalHostTests
{
    [Fact]
    public void Local_mode_requires_an_explicit_private_directory_and_https_port()
    {
        var path = Path.Combine(Path.GetTempPath(), "SuvdDentFunctionalLocal");
        var options = FunctionalLocalOptions.Parse(
            ["--functional-local", "--functional-port", "7235", "--functional-data-dir", path, "--functional-demo-catalog"]);
        Assert.Equal(7235, options.Port);
        Assert.Equal(path, options.DataDirectory);
        Assert.True(options.DemoCatalog);
        Assert.Throws<FunctionalLocalFailure>(() =>
            FunctionalLocalOptions.Parse(["--functional-local", "--functional-port", "7235"]));
        Assert.Throws<FunctionalLocalFailure>(() =>
            FunctionalLocalOptions.Parse(["--functional-local", "--functional-port", "80", "--functional-data-dir", path]));
        Assert.Throws<FunctionalLocalFailure>(() =>
            FunctionalLocalOptions.Parse(["--functional-local", "--functional-port", "7235", "--functional-data-dir", "relative"]));
        Assert.Throws<FunctionalLocalFailure>(() =>
            FunctionalLocalOptions.Parse(["--functional-local", "--functional-port", "7235", "--functional-data-dir", path, "--urls", "https://0.0.0.0"]));
    }

    [Fact]
    public void Gmail_settings_allowlist_does_not_copy_other_configuration()
    {
        var settings = FunctionalLocalHost.Settings(Config(new()
        {
            ["Email:Username"] = "sender@synthetic.test",
            ["Email:Password"] = "synthetic-local-only",
            ["Database:Provider"] = "PostgreSQL",
            ["ConnectionStrings:Default"] = "DO NOT COPY",
            ["Notifications:Sms:Enabled"] = "true",
            ["Kestrel:Endpoints:Public:Url"] = "https://0.0.0.0"
        }));
        Assert.Equal("smtp.gmail.com", settings["Email:Host"]);
        Assert.Equal("587", settings["Email:Port"]);
        Assert.Equal("sender@synthetic.test", settings["Email:From"]);
        Assert.DoesNotContain("Database:Provider", settings.Keys);
        Assert.DoesNotContain("ConnectionStrings:Default", settings.Keys);
        Assert.DoesNotContain("Notifications:Sms:Enabled", settings.Keys);
        Assert.DoesNotContain("Kestrel:Endpoints:Public:Url", settings.Keys);
    }

    [Theory]
    [InlineData("another.smtp.test", "587", "synthetic-local-only")]
    [InlineData("smtp.gmail.com", "465", "synthetic-local-only")]
    [InlineData("smtp.gmail.com", "587", "SET_VIA_ENVIRONMENT")]
    public void Unsafe_or_placeholder_SMTP_settings_fail_before_startup(string host, string port, string password)
    {
        var error = Assert.Throws<FunctionalLocalFailure>(() => FunctionalLocalHost.Settings(Config(new()
        {
            ["Email:Host"] = host, ["Email:Port"] = port,
            ["Email:Username"] = "sender@synthetic.test", ["Email:Password"] = password
        })));
        Assert.DoesNotContain("sender@synthetic.test", error.Message);
        Assert.DoesNotContain(password, error.Message);
    }

    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public async Task Owned_initialization_never_creates_a_patient_and_only_seeds_demo_catalog_when_requested(bool demo)
    {
        using var connection = new SqliteConnection("Data Source=:memory:");
        await connection.OpenAsync();
        await using var db = new AppDbContext(new DbContextOptionsBuilder<AppDbContext>().UseSqlite(connection).Options);
        await db.Database.EnsureCreatedAsync();
        var config = Config(new()
        {
            ["Seed:AdminPhone"] = "99887766", ["Seed:AdminPassword"] = "Synthetic admin password"
        });
        await FunctionalLocalHost.InitializeAsync(db, config, demo);
        await FunctionalLocalHost.InitializeAsync(db, config, !demo);
        var director = await db.Users.SingleAsync(user => user.Role == Role.Director);
        Assert.Equal("99887766", director.Phone);
        Assert.True(BCrypt.Net.BCrypt.Verify("Synthetic admin password", director.PasswordHash));
        Assert.Single(await db.Clinics.ToListAsync());
        Assert.False(await db.Users.AnyAsync(user => user.Role == Role.Patient));
        Assert.False(await db.Patients.AnyAsync());
        if (demo)
        {
            Assert.Equal(7, await db.DoctorWorkingHours.CountAsync());
            Assert.Contains("туршилт", (await db.Services.SingleAsync()).Name);
        }
        else
        {
            Assert.False(await db.DoctorProfiles.AnyAsync());
            Assert.False(await db.Services.AnyAsync());
        }
    }

    private static IConfiguration Config(Dictionary<string, string?> settings) =>
        new ConfigurationBuilder().AddInMemoryCollection(settings).Build();
}
