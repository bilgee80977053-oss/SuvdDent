using System.Collections.Concurrent;
using System.Data;
using System.Data.Common;
using System.Diagnostics;
using System.Net;
using System.Text.RegularExpressions;
using DentalApi.Contracts;
using DentalApi.Data;
using DentalApi.Models;
using DentalApi.Services;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Diagnostics;
using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;
using Npgsql;
using Xunit;
using Xunit.Abstractions;

namespace DentalApi.IntegrationTests;

internal sealed class PostgreSqlRecoveryTarget
{
    internal const string SocketVariable = "SUVDDENT_REHEARSAL_SOCKET";
    internal const string Upgrade = "rehearsal_upgrade";
    internal const string Pre = "rehearsal_pre_restore";
    internal const string Post = "rehearsal_post_restore";
    private const string Role = "suvddent_rehearsal";
    private readonly string socket, marker, database, bin;
    private PostgreSqlRecoveryTarget(string database)
    {
        this.database = database;
        socket = Environment.GetEnvironmentVariable(SocketVariable) ?? "";
        marker = Environment.GetEnvironmentVariable("SUVDDENT_REHEARSAL_MARKER") ?? "";
        bin = Environment.GetEnvironmentVariable("SUVDDENT_REHEARSAL_PGBIN") ?? "";
        if (!OperatingSystem.IsLinux() || !Regex.IsMatch(socket, @"\A/tmp/suvddent-pg18\.[a-zA-Z0-9]{8}/socket\z") ||
            !Regex.IsMatch(marker, @"\A[0-9a-f]{32}\z") || !Directory.Exists(socket) || !Path.IsPathFullyQualified(bin))
            throw new InvalidOperationException("Disposable PostgreSQL 18 fixture marker or socket was missing.");
    }

    internal static PostgreSqlRecoveryTarget Open(string database) => database is Upgrade or Pre or Post
        ? new(database) : throw new InvalidOperationException("Unknown disposable fixture database.");
    internal string ConnectionString => new NpgsqlConnectionStringBuilder
    {
        Host = socket, Database = database, Username = Role, Pooling = false, Enlist = false,
        SearchPath = "public", Timeout = 5, CommandTimeout = 20, IncludeErrorDetail = false, LogParameters = false
    }.ConnectionString;
    internal PostgreSqlAppDbContext Context(params IInterceptor[] interceptors) => new(
        new DbContextOptionsBuilder<PostgreSqlAppDbContext>().UseNpgsql(ConnectionString).AddInterceptors(interceptors).Options);
    internal async Task VerifyAsync()
    {
        await using var connection = new NpgsqlConnection(ConnectionString);
        await connection.OpenAsync();
        await using var cmd = new NpgsqlCommand("""
            SELECT current_database(), current_user, current_setting('server_version_num')::int,
              current_setting('suvddent.rehearsal_marker', true), inet_server_addr() IS NULL,
              current_setting('listen_addresses')
            """, connection);
        await using var row = await cmd.ExecuteReaderAsync();
        if (!await row.ReadAsync() || row.GetString(0) != database || row.GetString(1) != Role ||
            row.GetInt32(2) is < 180000 or >= 190000 || row.IsDBNull(3) || row.GetString(3) != marker ||
            !row.GetBoolean(4) || row.GetString(5) != "")
            throw new InvalidOperationException("PostgreSQL fixture identity mismatch; no rehearsal write attempted.");
    }

    internal async Task RunArchiveAsync(bool restore, string phase)
    {
        if (phase is not ("pre" or "post") || (restore ? database != (phase == "pre" ? Pre : Post) : database != Upgrade))
            throw new InvalidOperationException("Archive phase or target mismatch.");
        await VerifyAsync();
        var path = Path.Combine(Path.GetDirectoryName(socket)!, phase + ".dump");
        var tool = restore ? "pg_restore" : "pg_dump";
        var p = new ProcessStartInfo(Path.Combine(bin, tool))
        { RedirectStandardError = true, RedirectStandardOutput = true, UseShellExecute = false };
        foreach (var k in p.Environment.Keys.Where(k => k.StartsWith("PG", StringComparison.Ordinal)).ToArray())
            p.Environment.Remove(k);
        foreach (var arg in new[] {"--host", socket, "--username", Role, "--no-password", "--no-owner", "--no-privileges"})
            p.ArgumentList.Add(arg);
        foreach (var arg in restore
            ? new[] {"--exit-on-error", "--single-transaction", "--dbname", database, path}
            : new[] {"--format=custom", "--file", path, "--dbname", database})
            p.ArgumentList.Add(arg);
        using var process = Process.Start(p) ?? throw new InvalidOperationException(tool + " did not start.");
        var err = process.StandardError.ReadToEndAsync();
        var stdout = process.StandardOutput.ReadToEndAsync();
        using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(40));
        try { await process.WaitForExitAsync(timeout.Token); }
        catch (OperationCanceledException) { process.Kill(entireProcessTree: true); throw; }
        await Task.WhenAll(err, stdout); // Do not print arbitrary child output.
        if (process.ExitCode != 0) throw new InvalidOperationException($"{tool} ({phase}) exited with {process.ExitCode}.");
        if (!restore) Assert.True(new FileInfo(path).Length > 0);
    }

    internal async Task<SortedDictionary<string, string>> FingerprintAsync()
    {
        await VerifyAsync();
        await using var connection = new NpgsqlConnection(ConnectionString);
        await connection.OpenAsync();
        var names = new List<string>();
        await using (var tables = new NpgsqlCommand("SELECT tablename FROM pg_tables WHERE schemaname = 'public' ORDER BY tablename", connection))
        await using (var rows = await tables.ExecuteReaderAsync())
            while (await rows.ReadAsync()) names.Add(rows.GetString(0));
        var result = new SortedDictionary<string, string>(StringComparer.Ordinal);
        using var quotes = new NpgsqlCommandBuilder();
        foreach (var name in names)
        {
            var table = quotes.QuoteIdentifier(name);
            await using var cmd = new NpgsqlCommand($"""
                SELECT count(*)::text || ':' || md5(coalesce(string_agg(to_jsonb(t)::text, E'\n'
                    ORDER BY to_jsonb(t)::text COLLATE "C"), '')) FROM public.{table} t
                """, connection);
            result.Add(name, (string)(await cmd.ExecuteScalarAsync())!);
        }
        return result;
    }
}

public sealed class DisposablePostgreSqlFactAttribute : FactAttribute
{
    public DisposablePostgreSqlFactAttribute()
    {
        if (Environment.GetEnvironmentVariable(PostgreSqlRecoveryTarget.SocketVariable) is null)
            Skip = "Run only through the isolated PostgreSQL 18 recovery launcher.";
    }
}

[Trait("Category", "DisposablePostgreSqlRecovery")]
public sealed class PostgreSqlRecoveryRehearsalTests(ITestOutputHelper output)
{
    private static readonly string[] MigrationIds =
    [
        "20261027132306_PostgreSqlBaseline",
        "20261027180725_AddPostgreSqlAppointmentFoundation",
        "20261102165221_AddPostgreSqlNotificationOutbox",
        "20261102180315_AddPostgreSqlPhoneVerificationChallenges",
        "20261125115303_AddPostgreSqlClinicTenantRootForeignKeys",
        "20261126070352_EnforceAppointmentIntegrity",
        "20261127122656_AddPostgreSqlAppointmentReschedules",
        "20261127123142_AddPostgreSqlClinicalAuditTrail",
        "20261127124418_AddPostgreSqlTreatmentRecords",
        "20261127125155_AddPostgreSqlTreatmentAddenda",
        "20261127150425_AddPostgreSqlPerformedProcedures"
    ];

    [DisposablePostgreSqlFact]
    public async Task Two_clinics_migrate_from_seven_to_eleven_and_both_backup_points_restore()
    {
        var target = PostgreSqlRecoveryTarget.Open(PostgreSqlRecoveryTarget.Upgrade);
        var pre = PostgreSqlRecoveryTarget.Open(PostgreSqlRecoveryTarget.Pre);
        var post = PostgreSqlRecoveryTarget.Open(PostgreSqlRecoveryTarget.Post);
        foreach (var db in new[] {target, pre, post})
            Assert.Empty(await db.FingerprintAsync());
        output.WriteLine("PASS environment: PostgreSQL 18, private Unix socket, three empty owned databases.");

        await using var migration = target.Context();
        Assert.Equal(MigrationIds, migration.Database.GetMigrations());
        var migrator = migration.GetService<IMigrator>();
        await migrator.MigrateAsync(MigrationIds[6]);
        await AssertHistory(target, 7);
        await using var app = await PostgreSqlApiFactory.StartRehearsalAsync(target);
        var data = await PrepareAsync(app);
        var baseline = await BookAsync(app, data, data.Start.AddHours(1));
        await AssertIsolationAsync(app, baseline);
        var before = await target.FingerprintAsync();
        Assert.Equal(19, before.Count);
        await target.RunArchiveAsync(false, "pre");

        await migrator.MigrateAsync(MigrationIds[^1]);
        await AssertHistory(target, 11);
        var upgraded = await target.FingerprintAsync();
        Assert.Equal(23, upgraded.Count);
        foreach (var (table, fingerprint) in before.Where(x => x.Key != "__EFMigrationsHistory"))
            Assert.Equal(fingerprint, upgraded[table]);
        foreach (var table in new[] {"ClinicalAuditEvents", "TreatmentRecords", "TreatmentAddenda", "PerformedProcedures"})
            Assert.StartsWith("0:", upgraded[table], StringComparison.Ordinal);
        output.WriteLine("PASS migration: exact 7→11 history; all 18 legacy table fingerprints unchanged.");
        await AssertIsolationAsync(app, baseline);
        output.WriteLine("PASS API isolation: own booking 200; other clinic 404; patient admin 403, pre/post.");

        await AssertAuditIsolationAsync(app, baseline);
        output.WriteLine("PASS clinical audit: cross-clinic actor rejected by same-clinic FK; valid audit row is append-only.");
        await AssertRaceAsync(app, data);
        output.WriteLine("PASS booking: independent SERIALIZABLE sessions, exactly one 201 and one 409, exclusion constraint 23P01.");
        await AssertRollbackAsync(app);
        output.WriteLine("PASS rollback: real CHECK violation 23514 reverted the earlier service update.");
        var after = await target.FingerprintAsync();
        await target.RunArchiveAsync(false, "post");
        await pre.RunArchiveAsync(true, "pre");
        await post.RunArchiveAsync(true, "post");
        await AssertHistory(pre, 7);
        await AssertHistory(post, 11);
        Assert.Equal(before.ToArray(), (await pre.FingerprintAsync()).ToArray());
        Assert.Equal(after.ToArray(), (await post.FingerprintAsync()).ToArray());
        await AssertRestoredConstraintAsync(pre);
        await AssertRestoredConstraintAsync(post);
        await using (var restored = post.Context())
        {
            Assert.Single(await restored.Set<ClinicalAuditEvent>().AsNoTracking().ToArrayAsync());
            await AssertAuditImmutableAsync(restored);
        }
        output.WriteLine("PASS restore: both independent pg_restore targets match exact migration histories, all table fingerprints and booking exclusion.");
    }

    private static async Task AssertHistory(PostgreSqlRecoveryTarget target, int count)
    {
        await using var db = target.Context();
        Assert.Equal(MigrationIds.Take(count), await db.Database.GetAppliedMigrationsAsync());
    }

    private sealed record BookingFixture(DateTimeOffset Now, DateTimeOffset Start, int SecondPatientUserId);
    private sealed class FixedClock(DateTimeOffset now) : TimeProvider
    { public override DateTimeOffset GetUtcNow() => now; }

    private static AppointmentService Booking(AppDbContext db, DateTimeOffset now) =>
        new(db, new ClinicSchedulingPolicy(db, new MongoliaLocations()), new FixedClock(now));

    private static async Task<BookingFixture> PrepareAsync(PostgreSqlApiFactory app)
    {
        await app.CreatePatientAsync();
        await using var db = app.Context();
        var a = await db.Clinics.SingleAsync(c => c.Id == app.ClinicA.Id);
        a.CountryCode = "MN"; a.ProvinceOrCapitalCode = "11"; a.SoumOrDistrictCode = "1101";
        a.AddressLine = "Synthetic rehearsal"; a.TimeZoneId = "Asia/Ulaanbaatar";
        a.TimeZoneStatus = TimeZoneStatus.Verified; a.TimeZoneVerifiedByUserId = app.DirectorA.Id;
        a.TimeZoneVerifiedClinicId = a.Id; a.TimeZoneVerifiedAtUtc = DateTime.UtcNow;
        var second = new User { ClinicId = a.Id, FullName = "Synthetic patient", Email = "rehearsal-second@example.invalid",
            Role = Role.Patient, IsActive = true, IsEmailVerified = true, PasswordHash = "synthetic-unused" };
        db.Users.Add(second);
        await db.SaveChangesAsync();
        db.Patients.Add(new Patient { ClinicId = a.Id, UserId = second.Id, FullName = second.FullName });
        db.DoctorServices.Add(new DoctorService { ClinicId = a.Id, DoctorProfileId = app.ProfileA.Id,
            ServiceId = app.ServiceA.Id, DurationMinutes = 30, BufferBeforeMinutes = 5, BufferAfterMinutes = 10 });
        var zone = TimeZoneInfo.FindSystemTimeZoneById("Asia/Ulaanbaatar");
        var now = DateTimeOffset.UtcNow;
        var date = DateOnly.FromDateTime(TimeZoneInfo.ConvertTime(now, zone).DateTime).AddDays(2);
        db.DoctorWorkingHours.Add(new DoctorWorkingHours { ClinicId = a.Id, DoctorProfileId = app.ProfileA.Id,
            DayOfWeek = (int)date.DayOfWeek, StartMinute = 540, EndMinute = 780 });
        await db.SaveChangesAsync();
        return new(now, new DateTimeOffset(TimeZoneInfo.ConvertTimeToUtc(date.ToDateTime(new TimeOnly(9, 15)), zone)), second.Id);
    }

    private static CreateAppointmentRequest Request(PostgreSqlApiFactory app, DateTimeOffset start) =>
        new(app.ProfileA.Id, app.ServiceA.Id, start.ToString("O", System.Globalization.CultureInfo.InvariantCulture), Guid.NewGuid());

    private static async Task<int> BookAsync(PostgreSqlApiFactory app, BookingFixture data, DateTimeOffset start)
    {
        await using var db = app.Context();
        var reply = await Booking(db, data.Now).Create(app.ClinicA.Id, app.PatientA.Id, Request(app, start));
        Assert.Equal(201, reply.Status);
        return Assert.IsType<AppointmentResponse>(reply.Data).Id;
    }

    private static async Task AssertIsolationAsync(PostgreSqlApiFactory app, int appointmentId)
    {
        using var owner = app.Client(app.PatientA);
        using var foreign = app.Client(app.PatientB);
        using var own = await owner.GetAsync($"/api/appointments/{appointmentId}");
        using var denied = await foreign.GetAsync($"/api/appointments/{appointmentId}");
        using var admin = await foreign.GetAsync("/api/admin/services");
        Assert.Equal(HttpStatusCode.OK, own.StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, denied.StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, admin.StatusCode);
    }

    private sealed class Gate : DbCommandInterceptor
    {
        private int count;
        private readonly TaskCompletionSource ready = new(TaskCreationOptions.RunContinuationsAsynchronously);
        internal ConcurrentBag<int> Backends { get; } = new();
        public override async ValueTask<InterceptionResult<DbDataReader>> ReaderExecutingAsync(DbCommand command,
            CommandEventData data, InterceptionResult<DbDataReader> result, CancellationToken cancellation = default)
        {
            if (command.CommandText.StartsWith("SELECT EXISTS", StringComparison.Ordinal) &&
                command.CommandText.Contains("\"Appointments\"", StringComparison.Ordinal))
            {
                Assert.Equal(IsolationLevel.Serializable, command.Transaction!.IsolationLevel);
                Backends.Add(((NpgsqlConnection)command.Connection!).ProcessID);
                if (Interlocked.Increment(ref count) == 2) ready.TrySetResult();
                await ready.Task.WaitAsync(TimeSpan.FromSeconds(15), cancellation);
            }
            return result;
        }
    }

    private static async Task AssertRaceAsync(PostgreSqlApiFactory app, BookingFixture data)
    {
        var gate = new Gate();
        var beforeB = await app.SnapshotBAsync();
        await using var first = app.Context(gate);
        await using var second = app.Context(gate);
        var a = Request(app, data.Start);
        var b = Request(app, data.Start);
        var results = await Task.WhenAll(Booking(first, data.Now).Create(app.ClinicA.Id, app.PatientA.Id, a),
            Booking(second, data.Now).Create(app.ClinicA.Id, data.SecondPatientUserId, b));
        Assert.Equal(new[] {201, 409}, results.Select(r => r.Status).Order());
        Assert.Equal(2, gate.Backends.Distinct().Count());
        await using var verify = app.Context();
        Assert.Single(await verify.Appointments.AsNoTracking().Where(x => x.StartUtc == data.Start).ToArrayAsync());
        Assert.Equal(beforeB, await app.SnapshotBAsync());
        await AssertDuplicateRejected(verify);
    }

    private static async Task AssertDuplicateRejected(AppDbContext db)
    {
        var original = await db.Appointments.AsNoTracking().OrderBy(a => a.Id).FirstAsync();
        await using var tx = await db.Database.BeginTransactionAsync();
        var err = await Assert.ThrowsAsync<PostgresException>(() => db.Database.ExecuteSqlInterpolatedAsync($"""
            INSERT INTO "Appointments" ("ClinicId", "PatientId", "DoctorProfileId", "ServiceId", "StartUtc",
                          "EndUtc", "OccupiedStartUtc", "OccupiedEndUtc", "DurationMinutesSnapshot",
                          "BufferBeforeMinutesSnapshot", "BufferAfterMinutesSnapshot", "ClinicTimeZoneIdSnapshot",
                          "RequestId", "Status", "CreatedAtUtc")
            SELECT "ClinicId", "PatientId", "DoctorProfileId", "ServiceId", "StartUtc",
                   "EndUtc", "OccupiedStartUtc", "OccupiedEndUtc", "DurationMinutesSnapshot",
                   "BufferBeforeMinutesSnapshot", "BufferAfterMinutesSnapshot", "ClinicTimeZoneIdSnapshot",
                   {Guid.NewGuid()}, "Status", "CreatedAtUtc" FROM "Appointments" WHERE "Id" = {original.Id}
            """));
        Assert.Equal("23P01", err.SqlState);
        await tx.RollbackAsync();
    }

    private static async Task AssertRestoredConstraintAsync(PostgreSqlRecoveryTarget target)
    {
        await using var db = target.Context();
        await AssertDuplicateRejected(db);
    }

    private static async Task AssertAuditIsolationAsync(PostgreSqlApiFactory app, int appointmentId)
    {
        await using var db = app.Context();
        var err = await Assert.ThrowsAsync<PostgresException>(() => db.Database.ExecuteSqlInterpolatedAsync($"""
            INSERT INTO "ClinicalAuditEvents" ("ClinicId","AppointmentId","ActorUserId","Action","OccurredUtc","CorrelationId")
            VALUES ({app.ClinicA.Id},{appointmentId},{app.DoctorB.Id},'HistoryRead',{DateTimeOffset.UtcNow},{Guid.NewGuid()})
            """));
        Assert.Equal("23503", err.SqlState);
        db.Set<ClinicalAuditEvent>().Add(new ClinicalAuditEvent
        {
            ClinicId = app.ClinicA.Id, AppointmentId = appointmentId, ActorUserId = app.DoctorA.Id,
            Action = ClinicalAuditAction.HistoryRead, OccurredUtc = DateTimeOffset.UtcNow, CorrelationId = Guid.NewGuid()
        });
        await db.SaveChangesAsync();
        await AssertAuditImmutableAsync(db);
    }

    private static async Task AssertAuditImmutableAsync(AppDbContext db)
    {
        var err = await Assert.ThrowsAsync<PostgresException>(() => db.Database.ExecuteSqlRawAsync(
            """UPDATE "ClinicalAuditEvents" SET "OccurredUtc" = "OccurredUtc" + interval '1 second'"""));
        Assert.Equal("55000", err.SqlState);
    }

    private static async Task AssertRollbackAsync(PostgreSqlApiFactory app)
    {
        var beforeB = await app.SnapshotBAsync();
        await using (var db = app.Context())
        await using (var tx = await db.Database.BeginTransactionAsync(IsolationLevel.Serializable))
        {
            var updated = await db.Services.Where(s => s.Id == app.ServiceA2.Id && s.ClinicId == app.ClinicA.Id)
                .ExecuteUpdateAsync(s => s.SetProperty(x => x.Name, "Must roll back"));
            Assert.Equal(1, updated);
            var error = await Assert.ThrowsAsync<PostgresException>(() => db.Database.ExecuteSqlInterpolatedAsync($"""
                INSERT INTO "DoctorServices" ("ClinicId","DoctorProfileId","ServiceId","DurationMinutes",
                       "BufferBeforeMinutes","BufferAfterMinutes","IsActive")
                VALUES ({app.ClinicA.Id},{app.ProfileA.Id},{app.ServiceA2.Id},0,0,0,true)
                """));
            Assert.Equal("23514", error.SqlState);
            await tx.RollbackAsync();
        }
        await using var verify = app.Context();
        Assert.Equal(app.ServiceA2.Name, (await verify.Services.SingleAsync(s => s.Id == app.ServiceA2.Id)).Name);
        Assert.False(await verify.DoctorServices.AnyAsync(s => s.ClinicId == app.ClinicA.Id && s.ServiceId == app.ServiceA2.Id));
        Assert.Equal(beforeB, await app.SnapshotBAsync());
    }
}
