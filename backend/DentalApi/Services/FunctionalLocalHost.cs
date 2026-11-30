using System.Globalization;
using System.Net;
using System.Security.Cryptography;
using DentalApi.Data;
using DentalApi.Models;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.AspNetCore.StaticFiles;
using Microsoft.Data.Sqlite;
using Microsoft.EntityFrameworkCore;

namespace DentalApi.Services;

// Explicitly separate from ordinary server startup and the synthetic academic runner.
internal sealed record FunctionalLocalOptions(int Port, string DataDirectory, bool DemoCatalog, bool MobileServer = false)
{
    internal static bool Requested(string[] args) => args.Contains("--functional-local", StringComparer.Ordinal) ||
        args.Contains("--functional-mobile-server", StringComparer.Ordinal);

    internal static FunctionalLocalOptions Parse(string[] args)
    {
        int? port = null;
        string? directory = null;
        var demo = false;
        var local = false;
        var mobile = false;
        for (var i = 0; i < args.Length; i++)
        {
            switch (args[i])
            {
                case "--functional-local" when !local && !mobile: local = true; break;
                case "--functional-mobile-server" when !local && !mobile: mobile = true; break;
                case "--functional-demo-catalog" when !demo: demo = true; break;
                case "--functional-port" when !port.HasValue && i + 1 < args.Length:
                    if (!int.TryParse(args[++i], NumberStyles.None, CultureInfo.InvariantCulture, out var number)
                        || number is < 1024 or > 65535) throw Usage();
                    port = number;
                    break;
                case "--functional-data-dir" when directory is null && i + 1 < args.Length:
                    directory = args[++i];
                    if (!Path.IsPathFullyQualified(directory) || directory.StartsWith(@"\\", StringComparison.Ordinal))
                        throw Usage();
                    break;
                default: throw Usage();
            }
        }
        return (local || mobile) && port.HasValue && directory is not null
            ? new(port.Value, Path.TrimEndingDirectorySeparator(Path.GetFullPath(directory)), demo, mobile)
            : throw Usage();
    }

    private static FunctionalLocalFailure Usage() => new(
        "Usage: --functional-local|--functional-mobile-server --functional-port 7235 --functional-data-dir <absolute local directory> [--functional-demo-catalog]");
}

internal sealed class FunctionalLocalFailure(string diagnostic) : Exception(diagnostic);

internal static class FunctionalLocalHost
{
    private const string OwnershipFile = ".suvddent-functional-local-v1";
    private const string DatabaseFile = "SuvdDent.Functional.local.sqlite";
    private const string LockFile = ".suvddent-functional-instance";
    private const string KeysDirectory = "local-data-protection";
    private const string ClinicName = "Дархан-Уул • Suvd Dent";
    private const string ClinicAddress = "Дархан-Уул, Дархан сум • төв салбар";

    internal static WebApplicationBuilder Build(FunctionalLocalOptions options, out IDisposable lease)
    {
        var basePath = AppContext.BaseDirectory;
        var webPath = Path.Combine(basePath, "wwwroot");
        if (!options.MobileServer && (!File.Exists(Path.Combine(webPath, "index.html")) ||
            !File.Exists(Path.Combine(webPath, "flutter_bootstrap.js"))))
            throw new FunctionalLocalFailure("Published Flutter web files are missing from runtime/wwwroot.");

        // Desktop uses its original User Secrets. The separate mobile child
        // reads only its launcher-provided Gmail keys, never User Secrets.
        var mail = options.MobileServer ? MobileFunctionalMail.ReadEnvironment() : ReadLocalUserSecrets();
        var store = options.DataDirectory;
        var ownership = Path.Combine(store,
            options.MobileServer ? ".suvddent-functional-mobile-v1" : OwnershipFile);
        var file = Path.Combine(store, options.MobileServer ? "SuvdDent.Functional.mobile.sqlite" : DatabaseFile);
        var lockFile = Path.Combine(store, LockFile);
        var keys = Path.Combine(store, KeysDirectory);
        var site = Path.TrimEndingDirectorySeparator(Path.GetFullPath(basePath));
        if (string.Equals(store, site, StringComparison.OrdinalIgnoreCase) ||
            store.StartsWith(site + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase) ||
            string.Equals(store, Path.GetPathRoot(store), StringComparison.OrdinalIgnoreCase))
            throw new FunctionalLocalFailure("[LOCAL_DATA] Use a separate, private local data directory, not the runtime directory or drive root.");

        CheckNotLinked(store, site);
        try
        {
            if (options.MobileServer && !OperatingSystem.IsWindows())
                Directory.CreateDirectory(store, UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute);
            else
                Directory.CreateDirectory(store);
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        {
            throw new FunctionalLocalFailure("[LOCAL_DATA] The private data directory could not be opened or created.");
        }
        if (options.MobileServer && !OperatingSystem.IsWindows() &&
            (File.GetUnixFileMode(store) & (UnixFileMode.GroupRead | UnixFileMode.GroupWrite | UnixFileMode.GroupExecute |
                UnixFileMode.OtherRead | UnixFileMode.OtherWrite | UnixFileMode.OtherExecute)) != 0)
            throw new FunctionalLocalFailure("[LOCAL_DATA] The mobile data directory must be private to the current account (0700).");
        CheckStoreFiles(ownership, file, lockFile, keys);
        foreach (var entry in Directory.EnumerateFileSystemEntries(store))
        {
            if (!File.Exists(ownership))
                throw new FunctionalLocalFailure("[LOCAL_DATA] The data directory is not empty or owned by SuvdDent Functional.");
        }

        var first = !File.Exists(ownership);
        FileStream localLease;
        try { localLease = new FileStream(lockFile, FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.None); }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        {
            throw new FunctionalLocalFailure("[LOCAL_DATA] The dedicated data directory is already in use or cannot be opened.");
        }
        try
        {
            CheckStoreFiles(ownership, file, lockFile, keys);
            var marker = (options.MobileServer ? "SuvdDent.Functional.Mobile/v1\n" : "SuvdDent.Functional.Local/v1\n") + store;
            if (File.Exists(ownership))
            {
                if (!string.Equals(File.ReadAllText(ownership), marker, StringComparison.Ordinal) || !File.Exists(file))
                    throw new FunctionalLocalFailure("[LOCAL_DATA] The dedicated local database or its ownership marker is incomplete. Existing data was not opened or replaced.");
            }
            else
            {
                if (!first || Directory.EnumerateFileSystemEntries(store).Any(path => path != lockFile))
                    throw new FunctionalLocalFailure("[LOCAL_DATA] The data directory is not empty or owned by SuvdDent Functional.");
                using (var reserve = new FileStream(file, FileMode.CreateNew, FileAccess.Write, FileShare.None)) { }
                using (var reserve = new FileStream(ownership, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                using (var writer = new StreamWriter(reserve)) writer.Write(marker);
            }

            Directory.CreateDirectory(keys);
            var builder = WebApplication.CreateBuilder(new WebApplicationOptions
            {
                Args = [],
                ApplicationName = typeof(Program).Assembly.GetName().Name,
                EnvironmentName = Environments.Production,
                ContentRootPath = basePath,
                WebRootPath = options.MobileServer ? null : webPath
            });
            // Never inherit user-secret DB settings, ASPNETCORE configured endpoints, injected
            // SMTP environment, forwarding, or application/development settings in this mode.
            builder.Configuration.Sources.Clear();
            var configuration = new Dictionary<string, string?>(mail)
            {
                ["AllowedHosts"] = "localhost;127.0.0.1",
                ["Database:Provider"] = DatabaseProviderSettings.Sqlite,
                ["ConnectionStrings:Default"] = new SqliteConnectionStringBuilder
                {
                    DataSource = file, Mode = SqliteOpenMode.ReadWrite, Pooling = false, ForeignKeys = true
                }.ToString(),
                ["Jwt:Key"] = Convert.ToBase64String(RandomNumberGenerator.GetBytes(48)),
                ["Jwt:Issuer"] = "SuvdDentFunctionalClinic",
                ["Jwt:Audience"] = "SuvdDentFunctionalPatient",
                ["Jwt:ExpireHours"] = "2",
                ["PlatformJwt:Key"] = Convert.ToBase64String(RandomNumberGenerator.GetBytes(48)),
                ["PlatformJwt:Issuer"] = "SuvdDentFunctionalPlatform",
                ["PlatformJwt:Audience"] = "SuvdDentFunctionalPlatformClient",
                ["ForwardedHeaders:Enabled"] = "false",
                ["Notifications:WorkerEnabled"] = "true",
                ["Notifications:Sms:Enabled"] = "false",
                ["AppointmentEmail:Enabled"] = "true",
                ["Features:ClinicalTreatment"] = "true",
                ["Features:PerformedProcedureAcceptance"] = "true",
                ["Features:AssignedEncounterAcceptance"] = "true",
                ["Features:PatientHistoryAcceptance"] = "true"
            };
            builder.Configuration.AddInMemoryCollection(configuration);
            // Keep request, SMTP, and EF diagnostic context out of the local console.
            builder.Logging.ClearProviders();
            builder.Logging.AddSimpleConsole();
            builder.Logging.SetMinimumLevel(LogLevel.None);
            builder.WebHost.ConfigureKestrel(optionsBuilder =>
            {
                if (options.MobileServer)
                    optionsBuilder.Listen(IPAddress.Loopback, options.Port);
                else
                    optionsBuilder.Listen(IPAddress.Loopback, options.Port, listener => listener.UseHttps());
            });

            var protection = builder.Services.AddDataProtection()
                .SetApplicationName(options.MobileServer ? "SuvdDentFunctionalMobile/v1" : "SuvdDentFunctionalLocal/v1")
                .PersistKeysToFileSystem(new DirectoryInfo(keys));
            if (OperatingSystem.IsWindows()) protection.ProtectKeysWithDpapi();

            lease = localLease;
            return builder;
        }
        catch
        {
            localLease.Dispose();
            throw;
        }
    }

    private static Dictionary<string, string?> ReadLocalUserSecrets()
    {
        try { return Settings(new ConfigurationBuilder().AddUserSecrets<Program>(optional: true).Build()); }
        catch (Exception error) when (error is IOException or InvalidDataException or FormatException or UnauthorizedAccessException)
        {
            throw new FunctionalLocalFailure("[GMAIL_CONFIG] The existing DentalApi User Secrets could not be read.");
        }
    }

    internal static Dictionary<string, string?> Settings(IConfiguration secrets)
    {
        var username = secrets["Email:Username"];
        var password = secrets["Email:Password"];
        var from = secrets["Email:From"];
        var host = secrets["Email:Host"];
        var port = secrets["Email:Port"];
        if (!System.Net.Mail.MailAddress.TryCreate(username, out var address) ||
            !string.Equals(address.Address, username, StringComparison.OrdinalIgnoreCase) ||
            string.IsNullOrWhiteSpace(password) || password.StartsWith("SET_VIA_", StringComparison.OrdinalIgnoreCase) ||
            (host is not null && !host.Equals("smtp.gmail.com", StringComparison.OrdinalIgnoreCase)) ||
            (port is not null && port != "587"))
            throw new FunctionalLocalFailure(
                "[GMAIL_CONFIG] Existing DentalApi User Secrets need Gmail SMTP settings: Email:Username, Email:Password, smtp.gmail.com:587.");

        if (string.IsNullOrWhiteSpace(from)) from = username;
        if (!System.Net.Mail.MailAddress.TryCreate(from, out _))
            throw new FunctionalLocalFailure("[GMAIL_CONFIG] The existing SMTP sender address is not valid.");

        var settings = new Dictionary<string, string?>
        {
            ["Email:Host"] = "smtp.gmail.com", ["Email:Port"] = "587",
            ["Email:Username"] = username, ["Email:Password"] = password, ["Email:From"] = from,
            ["Seed:AdminPhone"] = secrets["Seed:AdminPhone"], ["Seed:AdminPassword"] = secrets["Seed:AdminPassword"]
        };
        if (!new EmailService(new ConfigurationBuilder().AddInMemoryCollection(settings).Build()).IsAvailable)
            throw new FunctionalLocalFailure("[GMAIL_CONFIG] Existing Gmail SMTP settings are incomplete or invalid.");
        return settings;
    }

    private static void CheckNotLinked(params string[] paths)
    {
        foreach (var path in paths)
            for (var cursor = path; !string.IsNullOrEmpty(cursor); cursor = Path.GetDirectoryName(cursor))
            {
                try
                {
                    if ((File.GetAttributes(cursor) & FileAttributes.ReparsePoint) != 0)
                        throw new FunctionalLocalFailure("[LOCAL_DATA] Linked directories or files cannot be used for the functional data store.");
                }
                catch (FileNotFoundException) { }
                catch (DirectoryNotFoundException) { }
            }
    }

    private static void CheckStoreFiles(string marker, string file, string instance, string keys) =>
        CheckNotLinked(marker, file, instance, keys, file + "-wal", file + "-shm", file + "-journal");

    internal static void ConfigureMiddleware(WebApplication app, int port, bool mobileServer = false)
    {
        app.Use(async (context, next) =>
        {
            var host = context.Request.Host;
            var isLocal = context.Connection.RemoteIpAddress is { } ip && IPAddress.IsLoopback(ip) &&
                (host.Host.Equals("localhost", StringComparison.OrdinalIgnoreCase) || host.Host == "127.0.0.1") &&
                host.Port == port && (mobileServer ? !context.Request.IsHttps : context.Request.IsHttps);
            var origin = context.Request.Headers.Origin.ToString();
            var sameOrigin = string.IsNullOrEmpty(origin) || (!mobileServer && origin == $"https://{host.Value}");
            var crossSite = context.Request.Headers["Sec-Fetch-Site"] == "cross-site";
            if (!isLocal || !sameOrigin || crossSite)
            {
                context.Response.StatusCode = StatusCodes.Status403Forbidden;
                return;
            }
            context.Response.Headers["X-Content-Type-Options"] = "nosniff";
            await next();
        });
        if (mobileServer) return; // Explicitly API only. The invitation gateway serves the PWA.
        var types = new FileExtensionContentTypeProvider();
        types.Mappings[".js"] = "text/javascript";
        types.Mappings[".mjs"] = "text/javascript";
        types.Mappings[".wasm"] = "application/wasm";
        app.UseDefaultFiles();
        app.UseStaticFiles(new StaticFileOptions
        {
            ContentTypeProvider = types,
            OnPrepareResponse = context =>
                context.Context.Response.Headers.CacheControl = "no-cache"
        });
    }

    internal static async Task InitializeAsync(AppDbContext db, IConfiguration config, bool demoCatalog)
    {
        if (!db.Database.IsSqlite())
            throw new FunctionalLocalFailure("[LOCAL_DATA] The functional app requires its own local SQLite store.");
        await SeedCatalogAsync(db, config, demoCatalog, cloud: false);
    }

    // Cloud startup can call this only after proving dedicated database ownership.
    internal static async Task SeedCatalogAsync(AppDbContext db, IConfiguration config, bool demoCatalog, bool cloud)
    {
        if (await db.Clinics.AnyAsync()) return;
        await using var transaction = await db.Database.BeginTransactionAsync();
        // Genuine patients always register themselves against Gmail OTP; none are prefilled.
        var clinic = new Clinic { Name = ClinicName };
        db.Clinics.Add(clinic);
        await db.SaveChangesAsync();

        var phone = config["Seed:AdminPhone"]?.Trim();
        var password = config["Seed:AdminPassword"];
        var administratorConfigured = phone is { Length: 8 } && phone.All(char.IsAsciiDigit) &&
            password is { Length: >= 12 } && System.Text.Encoding.UTF8.GetByteCount(password) <= 72;
        User? director = null;
        if (administratorConfigured || demoCatalog)
        {
            director = new User
            {
                ClinicId = clinic.Id, FullName = administratorConfigured ? "Захирал" : "Туршилтын зохицуулагч",
                Phone = administratorConfigured ? phone : null,
                PasswordHash = BCrypt.Net.BCrypt.HashPassword(administratorConfigured
                    ? password! : Convert.ToHexString(RandomNumberGenerator.GetBytes(32))),
                Role = Role.Director, IsActive = true
            };
            db.Users.Add(director);
            await db.SaveChangesAsync();
        }

        if (demoCatalog)
        {
            clinic.CountryCode = "MN";
            clinic.ProvinceOrCapitalCode = "45";
            clinic.SoumOrDistrictCode = "4501";
            clinic.AddressLine = ClinicAddress;
            clinic.WorkHours = "Туршилтын хуваарь: 09:00–17:00";
            clinic.TimeZoneId = "Asia/Ulaanbaatar";
            clinic.TimeZoneStatus = TimeZoneStatus.Verified;
            clinic.TimeZoneVerifiedAtUtc = DateTime.UtcNow;
            clinic.TimeZoneVerifiedByUserId = director!.Id;
            clinic.TimeZoneVerifiedClinicId = clinic.Id;

            var clinician = new User
            {
                ClinicId = clinic.Id, FullName = "Туршилтын эмч", Role = Role.Doctor, IsActive = true,
                PasswordHash = BCrypt.Net.BCrypt.HashPassword(Convert.ToHexString(RandomNumberGenerator.GetBytes(32)))
            };
            db.Users.Add(clinician);
            await db.SaveChangesAsync();
            var profile = new DoctorProfile
            {
                ClinicId = clinic.Id, UserId = clinician.Id, Specialty = "Шүдний үзлэг",
                Biography = cloud ? "Сургалтын зориулалттай зохиомол эмч." : "Зөвхөн локал туршилтад зориулсан жишээ эмч.", IsActive = true, IsPublished = true
            };
            var sample = new Service
            {
                ClinicId = clinic.Id, Name = "Шүдний үзлэг (туршилт)",
                Description = cloud ? "Сургалтын жишээ үйлчилгээ. Бодит үнэ биш." : "Локал туршилтын жишээ үйлчилгээ; үнэ нь бодит тариф биш.",
                MinPrice = 0, MaxPrice = 0, IsActive = true
            };
            db.AddRange(profile, sample);
            await db.SaveChangesAsync();
            db.Add(new DoctorService
            {
                ClinicId = clinic.Id, DoctorProfileId = profile.Id,
                ServiceId = sample.Id, DurationMinutes = 30, IsActive = true
            });
            for (var day = 0; day < 7; day++)
                db.Add(new DoctorWorkingHours
                {
                    ClinicId = clinic.Id, DoctorProfileId = profile.Id, DayOfWeek = day,
                    StartMinute = 540, EndMinute = 1020
                });
            await db.SaveChangesAsync();
            if ((await new ClinicSchedulingPolicy(db, new MongoliaLocations()).RequireVerifiedAsync(clinic.Id)).TimeZone is null)
                throw new FunctionalLocalFailure("The synthetic demo catalog failed its clinic timezone check.");
        }
        await transaction.CommitAsync();
    }
}
