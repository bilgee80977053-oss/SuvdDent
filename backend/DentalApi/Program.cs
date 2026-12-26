
using System.Threading.RateLimiting;
using System.Text;
using DentalApi.Data;
using DentalApi.Clinical;
using DentalApi.Services;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.EntityFrameworkCore;
using Microsoft.IdentityModel.Tokens;
using Microsoft.OpenApi;
using Microsoft.AspNetCore.HttpOverrides;

var cloudMode = args.Contains("--suvddent-cloud", StringComparer.Ordinal);
var functionalMode = FunctionalLocalOptions.Requested(args);
try
{
    if (cloudMode && args.Length != 1)
        throw new CloudDemoFailure("[MODE] Cloud mode must be the only command-line argument.");
    await StartAsync(args, functionalMode ? FunctionalLocalOptions.Parse(args) : null, cloudMode);
}
catch (CloudDemoFailure ex) when (cloudMode)
{
    Console.Error.WriteLine("SUVDDENT CLOUD STARTUP: " + ex.Message);
    Environment.ExitCode = 1;
}
catch (Exception ex) when (cloudMode)
{
    Console.Error.WriteLine($"SUVDDENT CLOUD STARTUP FAILED ({ex.GetType().Name}). Settings and database details were not logged.");
    Environment.ExitCode = 1;
}
catch (FunctionalLocalFailure ex) when (functionalMode)
{
    Console.Error.WriteLine("SUVDDENT FUNCTIONAL STARTUP: " + ex.Message);
    Environment.ExitCode = 1;
}
catch (Exception ex) when (functionalMode)
{
    Console.Error.WriteLine($"SUVDDENT FUNCTIONAL STARTUP FAILED ({ex.GetType().Name}). Check the localhost HTTPS certificate, port, and private data directory.");
    Environment.ExitCode = 1;
}

static async Task StartAsync(string[] args, FunctionalLocalOptions? functional, bool cloudMode)
{
var cloud = cloudMode ? CloudDemoHost.ReadEnvironment() : null;
IDisposable? functionalLease = null;
var emailSelfTest = args.Contains("--test-email", StringComparer.Ordinal);
var builder = cloud is not null ? CloudDemoHost.Build(cloud) : functional is null
    ? WebApplication.CreateBuilder(emailSelfTest ? args.Where(argument => argument != "--test-email").ToArray() : args)
    : FunctionalLocalHost.Build(functional, out functionalLease);
using var localLease = functionalLease;

// An explicitly requested Development SMTP self-test does not listen, touch
// a database, run migrations, seed accounts, or start the notification worker.
if (emailSelfTest)
{
    if (!builder.Environment.IsDevelopment())
    {
        Console.Error.WriteLine("SMTP тестийг зөвхөн Development орчинд ажиллуулна.");
        Environment.ExitCode = 1;
        return;
    }

    var emailService = new EmailService(builder.Configuration);
    var testEmail = builder.Configuration["Email:Username"];
    if (!emailService.IsAvailable || string.IsNullOrWhiteSpace(testEmail))
    {
        Console.Error.WriteLine("SMTP тест: Амжилтгүй. Имэйлийн тохиргоо дутуу эсвэл буруу байна.");
        Environment.ExitCode = 1;
        return;
    }

    try
    {
        await emailService.SendAsync(testEmail, "SuvdDent SMTP тест",
            "Энэ бол SuvdDent-ийн SMTP холболтын туршилт.");
        Console.WriteLine("SMTP тест: Амжилттай. Сервер хүлээн авсан; ирсэн имэйлийн хавтсаа шалгана уу.");
    }
    catch (Exception ex)
    {
        // Provider text can include account/address diagnostics. Print only the exception type.
        Console.Error.WriteLine($"SMTP төрөл: {ex.GetType().Name}");
        Console.Error.WriteLine("SMTP тест: Амжилтгүй. Тохиргоо, сүлжээ болон нэвтрэх эрхээ шалгана уу.");
        Environment.ExitCode = 1;
    }

    return;
}

// Controllers болон Swagger
builder.Services.AddControllers();
builder.Services.AddEndpointsApiExplorer();
builder.Services.AddExceptionHandler<GlobalExceptionHandler>();
builder.Services.AddProblemDetails();
builder.Services.AddHealthChecks().AddCheck<DatabaseHealthCheck>("database");
builder.Services.AddCors(options => options.AddPolicy("ConfiguredOrigins", policy =>
{
    var origins = StartupConfigurationValidator.AllowedOrigins(builder.Configuration);
    if (origins.Length > 0)
        policy.WithOrigins(origins).AllowAnyHeader().AllowAnyMethod();
}));

builder.Services.AddSwaggerGen(options =>
{
    options.OperationFilter<DentalApi.Controllers.BookingValidationOperationFilter>();
    options.AddSecurityDefinition("Bearer", new OpenApiSecurityScheme
    {
        Type = SecuritySchemeType.Http,
        Scheme = "bearer",
        BearerFormat = "JWT",
        Description = "Нэвтрэх үед авсан JWT токеноо оруулна уу."
    });

    options.AddSecurityRequirement(document =>
        new OpenApiSecurityRequirement
        {
            [new OpenApiSecuritySchemeReference("Bearer", document)] = []
        });
});

// Өгөгдлийн сангийн provider-ийг тохиргооноос сонгоно.
if (DatabaseProviderSettings.Selected(builder.Configuration) == DatabaseProviderSettings.PostgreSql)
    builder.Services.AddDbContext<AppDbContext, PostgreSqlAppDbContext>(options =>
        DatabaseProviderSettings.Configure(options, builder.Configuration));
else
    builder.Services.AddDbContext<AppDbContext>(options =>
        DatabaseProviderSettings.Configure(options, builder.Configuration));

// Үйлчилгээний бүртгэл
builder.Services.AddSingleton<JwtService>();
builder.Services.AddScoped<VerificationService>();
builder.Services.AddConfiguredClinicEmail(builder.Configuration);
builder.Services.AddScoped<IStaffInvitationSender, StaffInvitationEmailSender>();
builder.Services.AddScoped<StaffInvitationService>();
builder.Services.AddScoped<INotificationEmailSender, NotificationEmailSender>();
builder.Services.AddHttpClient<ISmsSender, GatewaySmsSender>(client => client.Timeout = TimeSpan.FromSeconds(15));
builder.Services.AddScoped<NotificationProcessor>();
builder.Services.AddHostedService<NotificationWorker>();
builder.Services.AddScoped<DoctorProfileService>();
builder.Services.AddScoped<SchedulingService>();
builder.Services.AddScoped<AppointmentService>();
builder.Services.AddScoped<ClinicalEncounterAccess>();
builder.Services.AddScoped<AssignedEncounterListService>();
builder.Services.AddScoped<StructuredProcedureDraftService>();
builder.Services.AddScoped<PerformedProcedureService>();
builder.Services.AddScoped<PatientPeriodHistoryService>();
builder.Services.AddScoped<ClinicalAuditTrail>();
builder.Services.AddScoped<IEncounterTreatmentService, EncounterTreatmentService>();
builder.Services.AddScoped<NotificationPreferenceService>();
builder.Services.AddDataProtection();
builder.Services.AddScoped<RegistrationOtpService>();
if (functional?.MobileServer == true || cloud is not null)
{
    builder.Services.AddSingleton<IRegistrationAdmissionPolicy, MobileFunctionalRegistrationAdmission>();
    builder.Services.AddScoped<IRegistrationConfirmationSink, EmailRegistrationConfirmationSink>();
}
builder.Services.AddScoped<PhoneVerificationService>();
builder.Services.AddScoped<IPhoneVerificationSmsSender, PhoneVerificationSmsSender>();
builder.Services.AddSingleton<PhoneVerificationRequestLimiter>();
builder.Services.AddScoped<PhoneVerificationRateLimitFilter>();
builder.Services.AddSingleton(TimeProvider.System);
builder.Services.AddSingleton<MongoliaLocations>();
builder.Services.AddScoped<ClinicLocationService>();
builder.Services.AddScoped<ClinicSchedulingPolicy>();

// JWT Authentication
builder.Services
    .AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(options =>
    {
        options.MapInboundClaims = false;

        options.TokenValidationParameters = new TokenValidationParameters
        {
            ValidateIssuer = true,
            ValidateAudience = true,
            ValidateLifetime = true,
            ValidateIssuerSigningKey = true,

            ValidIssuer = builder.Configuration["Jwt:Issuer"],
            ValidAudience = builder.Configuration["Jwt:Audience"],

            IssuerSigningKey = new SymmetricSecurityKey(
                Encoding.UTF8.GetBytes(
                    builder.Configuration["Jwt:Key"]!)),

            NameClaimType = "name",
            RoleClaimType = "role",

            ClockSkew = TimeSpan.FromMinutes(1)
        };

        // JWT баталгаажсаны дараа хэрэглэгчийн төлөвийг шалгах
        options.Events = new JwtBearerEvents
        {
            OnTokenValidated = async context =>
            {
                var principal = context.Principal;

                var userIdText =
                    principal?.FindFirst("userId")?.Value;

                var subjectText =
                    principal?.FindFirst("sub")?.Value;

                var clinicIdText =
                    principal?.FindFirst("clinicId")?.Value;

                var tokenVersionText =
                    principal?.FindFirst("tokenVersion")?.Value;

                var roleText =
                    principal?.FindFirst("role")?.Value;

                // Токены шаардлагатай мэдээллийг шалгах
                if (!int.TryParse(userIdText, out var userId) ||
                    !int.TryParse(subjectText, out var subjectId) ||
                    !int.TryParse(clinicIdText, out var clinicId) ||
                    !int.TryParse(
                        tokenVersionText, out var tokenVersion) ||
                    userId <= 0 ||
                    subjectId != userId ||
                    clinicId <= 0 ||
                    tokenVersion < 0 ||
                    string.IsNullOrWhiteSpace(roleText))
                {
                    context.Fail("Invalid token claims.");
                    return;
                }

                // Өгөгдлийн сангаас хэрэглэгчийг шалгах
                var db = context.HttpContext.RequestServices
                    .GetRequiredService<AppDbContext>();

                var user = await db.Users
                    .AsNoTracking()
                    .Where(u => u.Id == userId)
                    .Select(u => new
                    {
                        u.ClinicId,
                        u.TokenVersion,
                        u.IsActive,
                        u.Role
                    })
                    .FirstOrDefaultAsync(
                        context.HttpContext.RequestAborted);

                // Токены мэдээллийг өгөгдлийн сантай харьцуулах
                if (user is null ||
                    !user.IsActive ||
                    user.ClinicId != clinicId ||
                    user.TokenVersion != tokenVersion ||
                    user.Role.ToString() != roleText)
                {
                    context.Fail("Token revoked or user inactive.");
                    return;
                }
            }
        };
    });

builder.Services.AddAuthorization();
builder.Services.AddPlatformIdentity(builder.Configuration);
builder.Services.Configure<ForwardedHeadersOptions>(options =>
    ForwardedProxySettings.Configure(options, builder.Configuration));

// Хүсэлтийн тооны хязгаарлалт
builder.Services.AddRateLimiter(options =>
{
    options.RejectionStatusCode = 429;

    options.AddPolicy("platform-auth", context => RateLimitPartition.GetFixedWindowLimiter(
        partitionKey: context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
        factory: _ => new FixedWindowRateLimiterOptions { PermitLimit = 20, Window = TimeSpan.FromMinutes(1), QueueLimit = 0 }));

    // Separate request budgets for Director invitation sends and public acceptance.
    options.AddPolicy("staff-invites", context =>
        RateLimitPartition.GetFixedWindowLimiter(
            partitionKey: context.User.FindFirst("userId")?.Value ??
                context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
            factory: _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 5, Window = TimeSpan.FromMinutes(10),
                QueueLimit = 0, AutoReplenishment = true
            }));
    options.AddPolicy("staff-accept", context =>
        RateLimitPartition.GetFixedWindowLimiter(
            partitionKey: context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
            factory: _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 10, Window = TimeSpan.FromMinutes(10),
                QueueLimit = 0, AutoReplenishment = true
            }));

    options.AddPolicy("auth", context =>
        RateLimitPartition.GetFixedWindowLimiter(
            partitionKey:
                context.Connection.RemoteIpAddress?.ToString()
                ?? "unknown",

            factory: _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 5,
                Window = TimeSpan.FromMinutes(1),
                QueueLimit = 0,
                AutoReplenishment = true
            }));
});

var app = builder.Build();

// Нууц тохиргоо дутуу бол API-г ажиллуулахгүй.
StartupConfigurationValidator.Validate(app.Configuration, app.Environment.EnvironmentName);

app.UseExceptionHandler();

// Swagger зөвхөн Development орчинд
if (app.Environment.IsDevelopment())
{
    app.UseSwagger();
    app.UseSwaggerUI();
}

// PostgreSQL startup is explicitly opt-in and READ ONLY for the database schema.
// SQLite retains its existing migration and seeding behavior.
if (!app.Environment.IsEnvironment("Testing"))
{
    DatabaseProviderSettings.EnsureMigrationsReady(app.Configuration);
    using var scope = app.Services.CreateScope();
    var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();

    if (cloud is not null)
        await CloudDemoHost.PrepareDatabaseAsync(db, app.Configuration, cloud);
    else if (functional is not null)
    {
        await db.Database.MigrateAsync();
        await FunctionalLocalHost.InitializeAsync(db, app.Configuration, functional.DemoCatalog);
    }
    else if (DatabaseProviderSettings.Selected(app.Configuration) == DatabaseProviderSettings.PostgreSql)
    {
        await DatabaseProviderSettings.VerifyPostgreSqlSchemaAsync(db);
        app.Logger.LogInformation(
            "PostgreSQL migration history verified. Startup did not apply migrations or seed data.");
    }
    else
    {
        db.Database.Migrate();
        var seedPhone = app.Configuration["Seed:AdminPhone"];
        var seedPassword = app.Configuration["Seed:AdminPassword"];
        if (app.Environment.IsDevelopment() ||
            (!string.IsNullOrWhiteSpace(seedPhone) && !string.IsNullOrWhiteSpace(seedPassword)))
        {
            // Do not publish fictional prices or pretend the clinic offers sample services.
            DbSeeder.Seed(db, seedPhone, seedPassword, app.Logger, includeSampleServices: false);
        }
        else
        {
            app.Logger.LogWarning("Seed:AdminPhone болон Seed:AdminPassword тохиргоогүй тул seed алгаслаа.");
        }
    }
}

// Middleware
if (ForwardedProxySettings.Enabled(app.Configuration))
    app.UseForwardedHeaders();

if (functional?.MobileServer != true && cloud is null)
{
    if (!app.Environment.IsDevelopment())
        app.UseHsts();
    app.UseHttpsRedirection();
}
if (functional is not null)
    FunctionalLocalHost.ConfigureMiddleware(app, functional.Port, functional.MobileServer);
if (cloud is not null)
    FunctionalLocalHost.ConfigureMiddleware(app, cloud.Port, mobileServer: true);

app.UseRouting();
app.UseCors("ConfiguredOrigins");

// Authentication, throttling and authorization can finish before MVC result filters run.
app.Use(async (context, next) =>
{
    if (context.GetEndpoint()?.Metadata.GetMetadata<DentalApi.Controllers.NoStoreAuthResponseAttribute>() is not null)
        context.Response.Headers.CacheControl = "no-store";
    await next(context);
});

app.UseAuthentication();
app.UseRateLimiter();
app.UseAuthorization();

app.MapControllers();
app.MapHealthChecks("/health").AllowAnonymous();

if (functional is not null)
    app.Lifetime.ApplicationStarted.Register(() => Console.WriteLine(functional.MobileServer
        ? $"SUVDDENT MOBILE FUNCTIONAL READY {functional.Port}"
        : $"SUVDDENT FUNCTIONAL READY {functional.Port}"));
if (cloud is not null)
    app.Lifetime.ApplicationStarted.Register(() => Console.WriteLine("SUVDDENT CLOUD READY"));
app.Run();
}

// Exposes the entry point to WebApplicationFactory integration tests.
public partial class Program { }
