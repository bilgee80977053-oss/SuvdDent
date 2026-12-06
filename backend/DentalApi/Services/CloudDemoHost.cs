using System.Globalization;
using System.Net;
using System.Net.Mail;
using System.Text.RegularExpressions;
using DentalApi.Data;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging.Console;
using Npgsql;

namespace DentalApi.Services;

internal sealed class CloudDemoFailure(string reason) : Exception(reason);

internal sealed record CloudDemoOptions(int Port, string ConnectionString, bool Bootstrap, string? Recipients);

internal static class CloudDemoHost
{
    private const string DatabaseName = "suvddent_cloud_demo";
    private const string BootstrapValue = "CREATE_ISOLATED_DEMO_ONLY";
    private const string Marker = "suvddent_cloud_demo_owner_v1";
    private const long LockId = 83085695212095551;

    internal static CloudDemoOptions ReadEnvironment()
    {
        if (!int.TryParse(Environment.GetEnvironmentVariable("SUVDDENT_DEMO_BACKEND_PORT") ?? "7359",
                NumberStyles.None, CultureInfo.InvariantCulture, out var port) || port is < 1024 or > 65535)
            throw new CloudDemoFailure("[PORT] A valid private backend port is required.");
        var url = Environment.GetEnvironmentVariable("SUVDDENT_CLOUD_DATABASE_URL");
        var approval = Environment.GetEnvironmentVariable("SUVDDENT_CLOUD_BOOTSTRAP");
        if (approval is not null && approval != BootstrapValue)
            throw new CloudDemoFailure("[DB_APPROVAL] Invalid bootstrap approval.");
        var recipients = ParseRecipients(Environment.GetEnvironmentVariable("SUVDDENT_CLOUD_ALLOWED_RECIPIENTS"));
        return new(port, ParseDatabaseUrl(url), approval == BootstrapValue, recipients);
    }

    // Public sign-up is only enabled by this exact, deliberate preview opt-in.
    // Default is the previous 1–10 consenting-recipient allowlist. Registration
    // cooldown, OTP expiry, verification attempt and auth rate limits stay active.
    internal static string? ParseRecipients(string? rawRecipients)
    {
        const string publicSignupApproval = "ENABLE_PUBLIC_EMAIL_REGISTRATION_PREVIEW_ONLY";
        if (rawRecipients == publicSignupApproval)
            return null;

        var recipients = rawRecipients?
            .Split(';', StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries) ?? [];
        if (recipients.Length is < 1 or > 10 || recipients.Any(recipient =>
                recipient.Length > 254 || !MailAddress.TryCreate(recipient, out var parsed) ||
                !recipient.Equals(parsed.Address, StringComparison.OrdinalIgnoreCase)))
            throw new CloudDemoFailure("[RECIPIENTS] Configure 1–10 consented email addresses or the explicit public-preview approval.");
        return string.Join(';', recipients);
    }

    internal static string ParseDatabaseUrl(string? raw)
    {
        if (!Uri.TryCreate(raw, UriKind.Absolute, out var url) ||
            url.Scheme is not ("postgres" or "postgresql") ||
            (url.Port != -1 && url.Port != 5432) || url.AbsolutePath != "/" + DatabaseName ||
            url.Fragment.Length != 0)
            throw InvalidTarget();

        var render = Regex.IsMatch(url.Host, @"\Adpg-[a-z0-9-]{6,90}\z", RegexOptions.CultureInvariant);
        var neon = Regex.IsMatch(url.Host,
            @"\Aep-[a-z0-9-]+(?:\.[a-z0-9-]+)+\.neon\.tech\z", RegexOptions.CultureInvariant) &&
            !url.Host.Split('.')[0].EndsWith("-pooler", StringComparison.Ordinal);
        // Only documented connection flags are accepted; the app enforces stricter Neon TLS.
        var channelBinding = ChannelBinding.Prefer;
        var flags = Microsoft.AspNetCore.WebUtilities.QueryHelpers.ParseQuery(url.Query);
        foreach (var (key, values) in flags)
        {
            if (render || values.Count != 1) throw InvalidTarget();
            if (key.Equals("sslmode", StringComparison.Ordinal) && values[0] is "require" or "verify-full")
                continue;
            if (key.Equals("channel_binding", StringComparison.Ordinal) && values[0] == "require")
            {
                channelBinding = ChannelBinding.Require;
                continue;
            }
            throw InvalidTarget();
        }
        if (!render && !neon) throw InvalidTarget();

        var pieces = url.GetComponents(UriComponents.UserInfo, UriFormat.UriEscaped).Split(':', 2);
        if (pieces.Length != 2 || pieces.Any(string.IsNullOrEmpty))
            throw new CloudDemoFailure("[DB_AUTH] Missing credentials in the dedicated database URL.");
        return new NpgsqlConnectionStringBuilder
        {
            Host = url.Host, Port = 5432, Database = DatabaseName,
            Username = Uri.UnescapeDataString(pieces[0]), Password = Uri.UnescapeDataString(pieces[1]),
            SslMode = neon ? SslMode.VerifyFull : SslMode.Require, ChannelBinding = channelBinding,
            SearchPath = "public", MaxPoolSize = 10, ConnectionIdleLifetime = 60,
            Timeout = 15, CommandTimeout = 30, IncludeErrorDetail = false
        }.ConnectionString;
    }

    private static CloudDemoFailure InvalidTarget() => new(
        "[DB_TARGET] Use a direct Neon endpoint or a Render Internal Database URL of suvddent_cloud_demo only.");

    internal static WebApplicationBuilder Build(CloudDemoOptions options)
    {
        var builder = WebApplication.CreateBuilder(new WebApplicationOptions
        {
            Args = [], ApplicationName = typeof(Program).Assembly.GetName().Name,
            EnvironmentName = Environments.Production, ContentRootPath = AppContext.BaseDirectory
        });
        // Do not read appsettings, development User Secrets or generic DB configuration.
        builder.Configuration.Sources.Clear();
        var config = new Dictionary<string, string?>
        {
            ["AllowedHosts"] = "127.0.0.1",
            ["Database:Provider"] = DatabaseProviderSettings.PostgreSql,
            ["ForwardedHeaders:Enabled"] = "false",
            ["Jwt:Key"] = Environment.GetEnvironmentVariable("Jwt__Key"),
            ["Jwt:Issuer"] = "SuvdDentCloudClinic", ["Jwt:Audience"] = "SuvdDentCloudPatient",
            ["Jwt:ExpireHours"] = "2",
            ["PlatformJwt:Key"] = Environment.GetEnvironmentVariable("PlatformJwt__Key"),
            ["PlatformJwt:Issuer"] = "SuvdDentCloudPlatform", ["PlatformJwt:Audience"] = "SuvdDentCloudPlatformClient",
            ["Notifications:WorkerEnabled"] = "true", ["Notifications:Sms:Enabled"] = "false",
            ["AppointmentEmail:Enabled"] = "true", ["Email:Transport"] = "GmailApi",
            [MobileFunctionalMail.AllowListKey] = options.Recipients
        };
        foreach (var field in new[] { "ClientId", "ClientSecret", "RefreshToken", "Sender" })
            config["Email:GmailApi:" + field] = Environment.GetEnvironmentVariable("Email__GmailApi__" + field);
        builder.Configuration.AddInMemoryCollection(config);
        // Set only guarded values consumed by the existing provider validator.
        Environment.SetEnvironmentVariable("ConnectionStrings__Default", options.ConnectionString);
        Environment.SetEnvironmentVariable(DatabaseProviderSettings.PostgreSqlStartupApprovalVariable,
            DatabaseProviderSettings.PostgreSqlStartupApprovalValue);
        builder.Logging.ClearProviders();
        // The Render entrypoint forwards only these diagnostic event lines
        // through a second, content-based allowlist. Keep unrelated logging off.
        builder.Logging.AddSimpleConsole(settings =>
        {
            settings.SingleLine = true;
            settings.ColorBehavior = LoggerColorBehavior.Disabled;
            settings.IncludeScopes = false;
        });
        builder.Logging.AddFilter<ConsoleLoggerProvider>((category, level) =>
            level == LogLevel.Warning &&
            (category == typeof(GmailApiSession).FullName || category == typeof(RegistrationOtpService).FullName));
        builder.WebHost.ConfigureKestrel(server => server.Listen(IPAddress.Loopback, options.Port));
        builder.Services.AddDataProtection().SetApplicationName("SuvdDentCloudDemo/v1").UseEphemeralDataProtectionProvider();
        return builder;
    }

    internal static async Task PrepareDatabaseAsync(AppDbContext db, IConfiguration config, CloudDemoOptions options)
    {
        if (db is not PostgreSqlAppDbContext || !db.Database.IsNpgsql())
            throw new CloudDemoFailure("[DB_PROVIDER] Dedicated PostgreSQL is required.");
        // Keep this session open so even two simultaneous deploys cannot bootstrap concurrently.
        await using var guard = new NpgsqlConnection(options.ConnectionString);
        await guard.OpenAsync();
        await using (var acquire = guard.CreateCommand())
        {
            acquire.CommandText = $"SELECT pg_try_advisory_lock({LockId})";
            if (await acquire.ExecuteScalarAsync() is not true)
                throw new CloudDemoFailure("[DB_BUSY] Another instance is checking or creating the database.");
        }

        bool owned;
        await using (var check = guard.CreateCommand())
        {
            check.CommandText = $"SELECT to_regclass('public.{Marker}') IS NOT NULL";
            owned = await check.ExecuteScalarAsync() is true;
        }
        if (!owned)
        {
            if (!options.Bootstrap)
                throw new CloudDemoFailure("[DB_NOT_INITIALIZED] Explicit approval is required for a new isolated database.");
            await using var reserve = guard.CreateCommand();
            reserve.CommandText = """
                SELECT NOT EXISTS (
                    SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
                     WHERE n.nspname NOT IN ('pg_catalog', 'information_schema')
                       AND n.nspname !~ '^pg_'
                )
                """;
            if (await reserve.ExecuteScalarAsync() is not true)
                throw new CloudDemoFailure("[DB_NOT_EMPTY] Refusing to write to an existing database.");
            reserve.CommandText = $"""
                CREATE TABLE public.{Marker} (id integer PRIMARY KEY CHECK (id = 1));
                INSERT INTO public.{Marker} (id) VALUES (1);
                """;
            await reserve.ExecuteNonQueryAsync();
        }
        else
        {
            await using var check = guard.CreateCommand();
            check.CommandText = $"SELECT count(*) FROM public.{Marker} WHERE id=1";
            if (await check.ExecuteScalarAsync() is not 1L)
                throw new CloudDemoFailure("[DB_OWNERSHIP] Dedicated database ownership is incomplete.");
        }
        if (options.Bootstrap)
        {
            // Never migrate a diverged history, even with bootstrap enabled.
            var expected = db.Database.GetMigrations().ToArray();
            var applied = (await db.Database.GetAppliedMigrationsAsync()).ToArray();
            if (expected.Length == 0 || !expected.Take(applied.Length).SequenceEqual(applied, StringComparer.Ordinal))
                throw new CloudDemoFailure("[DB_HISTORY] Schema is not from this application's migration chain.");
            await db.Database.MigrateAsync();
            await FunctionalLocalHost.SeedCatalogAsync(db, config, demoCatalog: true, cloud: true);
        }
        await DatabaseProviderSettings.VerifyPostgreSqlSchemaAsync(db);
        if (!await db.Clinics.AnyAsync(x => x.Id == 1))
            throw new CloudDemoFailure("[DB_CATALOG] The isolated catalog is not ready.");
    }
}
