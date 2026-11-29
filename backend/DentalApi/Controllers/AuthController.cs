
using System.Net.Mail;
using AppUser = DentalApi.Models.User;
using DentalApi.Data;
using DentalApi.Models;
using DentalApi.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.EntityFrameworkCore;

namespace DentalApi.Controllers;

public record RegisterRequest(
    string FullName,
    string? Phone,
    string? Email,
    string Password,
    int ClinicId = 1,
    string? VerificationMethod = null
);

public record LoginRequest(
    string Identifier,
    string Password,
    int ClinicId = 1
);

public record VerifyRequest(
    int UserId,
    string Code,
    string? RegistrationToken = null
);

public record RegistrationCodeRequest(
    int UserId,
    string? VerificationMethod,
    string? RegistrationToken
);

public record VerifyEmailRequest(
    string Email,
    string Code,
    int ClinicId = 1
);

public record ResendCodeRequest(
    string Email,
    int ClinicId = 1
);

public record ForgotPasswordRequest(
    string Email,
    int ClinicId = 1
);

public record ResetPasswordRequest(
    string Email,
    string Code,
    string NewPassword,
    int ClinicId = 1
);

public record AuthResponse(
    string Token,
    int UserId,
    string FullName,
    string Role,
    int ClinicId
);

[ApiController]
[Route("api/[controller]")]
public class AuthController(
    AppDbContext db,
    JwtService jwt,
    VerificationService verification,
    EmailService emailService,
    RegistrationOtpService registrationOtp,
    IEnumerable<IRegistrationAdmissionPolicy> registrationPolicies
) : ControllerBase
{
    [EnableRateLimiting("auth")]
    [HttpPost("register")]
    public async Task<IActionResult> Register(RegisterRequest r)
    {
        var phone = r.Phone?.Trim();
        var email = r.Email?.Trim().ToLowerInvariant();

        if (registrationPolicies.Any(policy =>
            !policy.Permits(phone, email, r.VerificationMethod, r.ClinicId)))
            return BadRequest(new
            {
                error = "Туршилтад @example.invalid хаяг ашиглана уу. Утас хоосон эсвэл 0000-ээр эхэлсэн 8 цифр байна."
            });

        if (string.IsNullOrWhiteSpace(r.FullName))
            return BadRequest(new { error = "Нэр шаардлагатай" });

        if (string.IsNullOrWhiteSpace(phone) &&
            string.IsNullOrWhiteSpace(email))
            return BadRequest(new
            {
                error = "Утас эсвэл имэйл оруулна уу"
            });

        if (!string.IsNullOrWhiteSpace(phone) &&
            (phone.Length < 8 || !phone.All(char.IsDigit)))
            return BadRequest(new { error = "Утасны дугаар буруу" });

        if (!string.IsNullOrWhiteSpace(email) &&
            (!MailAddress.TryCreate(email, out var address) ||
             address.Address != email))
            return BadRequest(new { error = "Имэйл хаяг буруу" });

        if (string.IsNullOrEmpty(r.Password) ||
            r.Password.Length < 8)
            return BadRequest(new
            {
                error = "Нууц үг 8-аас дээш тэмдэгттэй байна"
            });

        if (!await db.Clinics.AnyAsync(c => c.Id == r.ClinicId))
            return BadRequest(new { error = "Эмнэлэг олдсонгүй" });

        var method = r.VerificationMethod?.Trim().ToLowerInvariant();
        if (method is not null && System.Text.Encoding.UTF8.GetByteCount(r.Password) > 72)
            return BadRequest(new { error = "Нууц үг хэт урт байна." });

        if (method is not null)
        {
            phone = string.IsNullOrWhiteSpace(phone) ? null : phone;
            email = string.IsNullOrWhiteSpace(email) ? null : email;
            if (registrationOtp.ValidateStart(phone, email, method) is { } invalid)
                return OtpResponse(invalid);

            // Fetch both identifiers together, independent of the selected method.
            // Conflicting contacts from multiple accounts cannot recover any account.
            var matches = await db.Users.AsNoTracking()
                .Where(u => u.ClinicId == r.ClinicId &&
                    ((phone != null && u.Phone == phone) || (email != null && u.Email == email)))
                .Take(2).ToListAsync(HttpContext.RequestAborted);
            if (matches.Count > 0)
            {
                if (matches.Count == 1 && await registrationOtp.RecoverAsync(matches[0], phone, email,
                    r.Password, method, HttpContext.RequestAborted) is { } recovery)
                    return OtpResponse(recovery);
                return OtpResponse(RegistrationOtpService.StartUnavailable());
            }
        }
        else
        {
            // Older clients retain the pre-existing legacy registration contract.
            if (!string.IsNullOrWhiteSpace(phone) && await db.Users.AsNoTracking()
                    .AnyAsync(u => u.ClinicId == r.ClinicId && u.Phone == phone))
                return Conflict(new { error = "Утас бүртгэлтэй байна" });

            if (!string.IsNullOrWhiteSpace(email) && await db.Users.AsNoTracking()
                    .AnyAsync(u => u.ClinicId == r.ClinicId && u.Email == email))
                return Conflict(new { error = "Имэйл бүртгэлтэй байна" });
        }

        var user = new AppUser
        {
            ClinicId = r.ClinicId,
            FullName = r.FullName.Trim(),
            Phone = string.IsNullOrWhiteSpace(phone) ? null : phone,
            Email = string.IsNullOrWhiteSpace(email) ? null : email,
            PasswordHash = BCrypt.Net.BCrypt.HashPassword(r.Password),
            Role = Role.Patient,
            IsPhoneVerified = false,
            IsEmailVerified = false,
            IsActive = false,
            CreatedAt = DateTime.UtcNow
        };

        if (method is not null)
            return OtpResponse(await registrationOtp.RegisterAsync(user, method, HttpContext.RequestAborted));

        var code = verification.GenerateCode();
        var now = DateTime.UtcNow;

        await using (var transaction =
            await db.Database.BeginTransactionAsync())
        {
            db.Users.Add(user);
            await db.SaveChangesAsync();

            db.VerificationCodes.Add(new VerificationCode
            {
                UserId = user.Id,
                Channel = !string.IsNullOrWhiteSpace(user.Email)
                    ? "email"
                    : "sms",
                Purpose = "registration",
                CodeHash = verification.HashCode(code),
                CreatedAt = now,
                ExpiresAt = now.AddSeconds(120),
                IsUsed = false,
                FailedAttempts = 0
            });

            await db.SaveChangesAsync();
            await transaction.CommitAsync();
        }

        if (!string.IsNullOrWhiteSpace(user.Email))
        {
            try
            {
                await emailService.SendAsync(
                    user.Email,
                    "Nexora Platform | Бүртгэл баталгаажуулах код",
                    $"Сайн байна уу, {user.FullName}!\n\n" +
                    $"Таны баталгаажуулах код: {code}\n\n" +
                    "Код 120 секунд хүчинтэй.\n" +
                    "Та энэ имэйлд хариу бичих шаардлагагүй.\n" +
                    "Хэрэв та хүсэлт гаргаагүй бол энэ имэйлийг алгасна уу.\n\n" +
                    "Хүндэтгэсэн,\nNexora Platform"
                );
            }
            catch (Exception ex)
            {
                Console.Error.WriteLine(
                    $"SMTP төрөл: {ex.GetType().Name}");

                return StatusCode(503, new
                {
                    error = "Имэйл илгээхэд алдаа гарлаа. " +
                            "Бүртгэл идэвхжээгүй. " +
                            "Дараа нь код дахин хүсэх боломжтой."
                });
            }
        }

        return Ok(new
        {
            message = "Бүртгэлийн хүсэлт үүслээ. Баталгаажуулалт шаардлагатай.",
            userId = user.Id
        });
    }

    private IActionResult OtpResponse(RegistrationOtpResult result)
    {
        Response.Headers.CacheControl = "no-store";
        if (result.RetryAfter.HasValue)
            Response.Headers.RetryAfter = result.RetryAfter.Value.ToString(System.Globalization.CultureInfo.InvariantCulture);
        return StatusCode(result.Status, result.Body);
    }

    [EnableRateLimiting("auth")]
    [HttpPost("registration-code")]
    public async Task<IActionResult> RequestRegistrationCode(RegistrationCodeRequest request) =>
        OtpResponse(await registrationOtp.RequestAsync(request.UserId, request.RegistrationToken,
            (request.VerificationMethod ?? "").Trim().ToLowerInvariant(), HttpContext.RequestAborted));

    // Өмнө бүртгэгдсэн имэйл рүү шинэ код илгээх
    [EnableRateLimiting("auth")]
    [HttpPost("resend-code")]
    public async Task<IActionResult> ResendCode(ResendCodeRequest r)
    {
        var email = r.Email?.Trim().ToLowerInvariant();

        var response = new
        {
            message = "Баталгаажуулалт шаардлагатай бол шинэ код илгээх хүсэлтийг боловсруулна."
        };

        if (string.IsNullOrWhiteSpace(email) ||
            !MailAddress.TryCreate(email, out var address) ||
            address.Address != email)
            return Ok(response);

        var user = await db.Users.FirstOrDefaultAsync(u =>
            u.ClinicId == r.ClinicId &&
            u.Email == email &&
            !u.IsActive &&
            !u.IsEmailVerified);

        if (user is null || await registrationOtp.IsChoiceAccountAsync(user.Id))
            return Ok(response);

        var now = DateTime.UtcNow;

        var latest = await db.VerificationCodes
            .Where(v => v.UserId == user.Id &&
                        v.Channel == "email" &&
                        (v.Purpose == "registration" || v.Purpose == ""))
            .OrderByDescending(v => v.CreatedAt)
            .FirstOrDefaultAsync();

        // 60 секундийн дотор дахин код үүсгэхгүй
        if (latest is not null &&
            latest.CreatedAt.AddSeconds(60) > now)
            return Ok(response);

        var code = verification.GenerateCode();

        // Шинэ кодыг хадгалж, хуучин кодыг хүчингүй болгоно
        await using (var transaction =
            await db.Database.BeginTransactionAsync())
        {
            await db.VerificationCodes
                .Where(v =>
                    v.UserId == user.Id &&
                    v.Channel == "email" &&
                    (v.Purpose == "registration" || v.Purpose == "") &&
                    !v.IsUsed)
                .ExecuteUpdateAsync(setters => setters
                    .SetProperty(v => v.IsUsed, true));

            db.VerificationCodes.Add(new VerificationCode
            {
                UserId = user.Id,
                Channel = "email",
                Purpose = "registration",
                CodeHash = verification.HashCode(code),
                CreatedAt = now,
                ExpiresAt = now.AddSeconds(120),
                IsUsed = false,
                FailedAttempts = 0
            });

            await db.SaveChangesAsync();
            await transaction.CommitAsync();
        }

        try
        {
            await emailService.SendAsync(
                user.Email!,
                "Nexora Platform | Шинэ баталгаажуулах код",
                $"Сайн байна уу, {user.FullName}!\n\n" +
                $"Таны шинэ баталгаажуулах код: {code}\n\n" +
                "Код 120 секунд хүчинтэй.\n" +
                "Өмнөх баталгаажуулах код хүчингүй болсон.\n" +
                "Та энэ имэйлд хариу бичих шаардлагагүй.\n" +
                "Хэрэв та хүсэлт гаргаагүй бол энэ имэйлийг алгасна уу.\n\n" +
                "Хүндэтгэсэн,\nNexora Platform"
            );
        }
        catch (Exception ex)
        {
            Console.Error.WriteLine(
                $"SMTP төрөл: {ex.GetType().Name}");

            // Баталгаажуулалт идэвхгүй хэвээр үлдэнэ.
            // Дараагийн хүсэлтээр шинэ код авч болно.
            return StatusCode(503, new
            {
                error = "Имэйл үйлчилгээ түр ажиллахгүй байна."
            });
        }

        return Ok(response);
    }

    [EnableRateLimiting("auth")]
    [HttpPost("verify")]
    public async Task<IActionResult> Verify(VerifyRequest r) =>
        r.RegistrationToken is null
            ? await VerifyPendingRegistrationAsync(r.UserId, r.Code, emailOnly: false)
            : OtpResponse(await registrationOtp.ConfirmAsync(r.UserId, r.RegistrationToken, r.Code,
                HttpContext.RequestAborted));

    // Recover an email registration after the first SMTP delivery failed:
    // the initial 503 did not return the numeric user ID to the app.
    // Never reactivate staff accounts or bypass the original email OTP.
    [EnableRateLimiting("auth")]
    [HttpPost("verify-email")]
    public async Task<IActionResult> VerifyEmail(VerifyEmailRequest r)
    {
        const string invalid = "Код буруу эсвэл хугацаа дууссан.";
        var email = r.Email?.Trim().ToLowerInvariant();
        if (string.IsNullOrWhiteSpace(email) ||
            !MailAddress.TryCreate(email, out var address) ||
            address.Address != email ||
            string.IsNullOrWhiteSpace(r.Code) ||
            r.Code.Length != 6 || !r.Code.All(char.IsDigit))
            return BadRequest(new { error = invalid });

        var userId = await db.Users.AsNoTracking()
            .Where(u => u.ClinicId == r.ClinicId && u.Email == email &&
                        u.Role == Role.Patient && !u.IsActive && !u.IsEmailVerified)
            .Select(u => (int?)u.Id)
            .SingleOrDefaultAsync();
        if (!userId.HasValue)
            return BadRequest(new { error = invalid });

        return await VerifyPendingRegistrationAsync(userId.Value, r.Code, emailOnly: true);
    }

    private async Task<IActionResult> VerifyPendingRegistrationAsync(
        int userId, string code, bool emailOnly)
    {
        if (string.IsNullOrWhiteSpace(code) ||
            code.Length != 6 ||
            !code.All(char.IsDigit))
            return BadRequest(new
            {
                error = "6 оронтой код оруулна уу"
            });

        await using var transaction =
            await db.Database.BeginTransactionAsync();

        var user = await db.Users.FindAsync(userId);

        if (user is null || user.IsActive ||
            (emailOnly && (user.IsEmailVerified || user.Role != Role.Patient)))
            return BadRequest(new
            {
                error = "Баталгаажуулах боломжгүй"
            });

        var record = await db.VerificationCodes
            .Where(v => v.UserId == userId &&
                        !v.IsUsed &&
                        (v.Purpose == "registration" || v.Purpose == ""))
            .OrderByDescending(v => v.CreatedAt)
            .FirstOrDefaultAsync();

        if (record is null)
            return BadRequest(new
            {
                error = "Баталгаажуулах код олдсонгүй"
            });

        if (DateTime.UtcNow >= record.ExpiresAt)
            return BadRequest(new
            {
                error = "Кодын хугацаа дууссан"
            });

        if (record.FailedAttempts >= 5)
            return BadRequest(new
            {
                error = "Оролдлогын тоо хэтэрсэн"
            });

        if ((emailOnly && record.Channel != "email") ||
            (record.Channel != "email" && record.Channel != "sms"))
            return BadRequest(new
            {
                error = "Баталгаажуулах суваг буруу"
            });

        if (!verification.VerifyCode(code, record.CodeHash))
        {
            await db.VerificationCodes
                .Where(v =>
                    v.Id == record.Id &&
                    !v.IsUsed &&
                    v.FailedAttempts < 5 &&
                    v.ExpiresAt > DateTime.UtcNow)
                .ExecuteUpdateAsync(setters => setters
                    .SetProperty(
                        v => v.FailedAttempts,
                        v => v.FailedAttempts + 1));

            await transaction.CommitAsync();

            return BadRequest(new
            {
                error = "Баталгаажуулах код буруу"
            });
        }

        var updated = await db.VerificationCodes
            .Where(v =>
                v.Id == record.Id &&
                !v.IsUsed &&
                v.FailedAttempts < 5 &&
                v.ExpiresAt > DateTime.UtcNow)
            .ExecuteUpdateAsync(setters => setters
                .SetProperty(v => v.IsUsed, true));

        if (updated != 1)
            return BadRequest(new
            {
                error = "Кодыг ашиглах боломжгүй"
            });

        if (record.Channel == "email")
            user.IsEmailVerified = true;
        else
            user.IsPhoneVerified = true;

        user.IsActive = true;

        await db.SaveChangesAsync();
        await transaction.CommitAsync();

        return Ok(new
        {
            message = "Бүртгэл амжилттай баталгаажлаа",
            userId = user.Id
        });
    }

    // Имэйлээр нууц үг сэргээх код хүсэх
    [EnableRateLimiting("auth")]
    [HttpPost("forgot-password")]
    public async Task<IActionResult> ForgotPassword(ForgotPasswordRequest r)
    {
        // Имэйл бүртгэлтэй эсэхийг ил гаргахгүй.
        var response = new
        {
            message = "Хэрэв энэ имэйлээр баталгаажсан бүртгэл байгаа бол " +
                      "нууц үг сэргээх заавар илгээнэ."
        };

        var addressText = r.Email?.Trim().ToLowerInvariant();
        if (string.IsNullOrWhiteSpace(addressText) ||
            !MailAddress.TryCreate(addressText, out var parsedAddress) ||
            parsedAddress.Address != addressText)
            return Ok(response);

        var user = await db.Users.FirstOrDefaultAsync(u =>
            u.ClinicId == r.ClinicId &&
            u.Email == addressText &&
            u.IsActive &&
            u.IsEmailVerified);

        if (user is null)
            return Ok(response);

        var now = DateTime.UtcNow;
        var latest = await db.VerificationCodes
            .Where(v => v.UserId == user.Id &&
                        v.Channel == "email" &&
                        v.Purpose == "password-reset")
            .OrderByDescending(v => v.CreatedAt)
            .FirstOrDefaultAsync();

        // Тухайн хэрэглэгчид 60 секундэд нэг удаа, 24 цагт 5 хүртэл хүсэлт.
        if (latest is not null && latest.CreatedAt.AddSeconds(60) > now)
            return Ok(response);

        var recentCount = await db.VerificationCodes.CountAsync(v =>
            v.UserId == user.Id &&
            v.Purpose == "password-reset" &&
            v.CreatedAt > now.AddHours(-24));

        if (recentCount >= 5)
            return Ok(response);

        var code = verification.GenerateCode();
        var record = new VerificationCode
        {
            UserId = user.Id,
            Channel = "email",
            Purpose = "password-reset",
            CodeHash = verification.HashCode(code),
            CreatedAt = now,
            ExpiresAt = now.AddSeconds(120),
            IsUsed = false,
            FailedAttempts = 0
        };

        // Кодыг эхлээд хадгална. Амжилтгүй илгээлтийн кодыг хүчингүй болгоно.
        await using (var transaction = await db.Database.BeginTransactionAsync())
        {
            await db.VerificationCodes
                .Where(v => v.UserId == user.Id &&
                            v.Purpose == "password-reset" &&
                            !v.IsUsed)
                .ExecuteUpdateAsync(setters => setters
                    .SetProperty(v => v.IsUsed, true));

            db.VerificationCodes.Add(record);
            await db.SaveChangesAsync();
            await transaction.CommitAsync();
        }

        try
        {
            await emailService.SendAsync(
                user.Email!,
                "Nexora Platform | Нууц үг сэргээх код",
                $"Сайн байна уу, {user.FullName}!\n\n" +
                $"Нууц үг сэргээх код: {code}\n\n" +
                "Код 120 секунд хүчинтэй.\n" +
                "Хэрэв та хүсэлт гаргаагүй бол энэ имэйлийг алгасна уу.\n\n" +
                "Хүндэтгэсэн,\nNexora Platform");
        }
        catch (Exception ex)
        {
            Console.Error.WriteLine($"Нууц үг сэргээх имэйл илгээхэд алдаа: {ex.GetType().Name}");
            await db.VerificationCodes
                .Where(v => v.Id == record.Id && !v.IsUsed)
                .ExecuteUpdateAsync(setters => setters
                    .SetProperty(v => v.IsUsed, true));
        }

        return Ok(response);
    }

    // Зөвхөн password-reset зориулалтын кодоор нууц үг солих
    [EnableRateLimiting("auth")]
    [HttpPost("reset-password")]
    public async Task<IActionResult> ResetPassword(ResetPasswordRequest r)
    {
        var email = r.Email?.Trim().ToLowerInvariant();
        if (string.IsNullOrWhiteSpace(email) ||
            string.IsNullOrWhiteSpace(r.Code) ||
            r.Code.Length != 6 ||
            !r.Code.All(char.IsDigit) ||
            string.IsNullOrWhiteSpace(r.NewPassword) ||
            r.NewPassword.Length < 12 ||
            r.NewPassword.Length > 128)
            return BadRequest(new
            {
                error = "Имэйл, 6 оронтой код болон 12-128 тэмдэгтийн шинэ нууц үг оруулна уу."
            });

        await using var transaction = await db.Database.BeginTransactionAsync();
        var user = await db.Users.FirstOrDefaultAsync(u =>
            u.ClinicId == r.ClinicId &&
            u.Email == email &&
            u.IsActive && u.IsEmailVerified);

        if (user is null)
            return BadRequest(new { error = "Код буруу эсвэл хугацаа дууссан." });

        var record = await db.VerificationCodes
            .Where(v => v.UserId == user.Id &&
                        v.Channel == "email" &&
                        v.Purpose == "password-reset" &&
                        !v.IsUsed)
            .OrderByDescending(v => v.CreatedAt)
            .FirstOrDefaultAsync();

        if (record is null || record.ExpiresAt <= DateTime.UtcNow ||
            record.FailedAttempts >= 5)
            return BadRequest(new { error = "Код буруу эсвэл хугацаа дууссан." });

        if (!verification.VerifyCode(r.Code, record.CodeHash))
        {
            await db.VerificationCodes
                .Where(v => v.Id == record.Id && !v.IsUsed &&
                            v.FailedAttempts < 5 &&
                            v.ExpiresAt > DateTime.UtcNow)
                .ExecuteUpdateAsync(setters => setters
                    .SetProperty(v => v.FailedAttempts, v => v.FailedAttempts + 1));
            await transaction.CommitAsync();
            return BadRequest(new { error = "Код буруу эсвэл хугацаа дууссан." });
        }

        var updated = await db.VerificationCodes
            .Where(v => v.Id == record.Id && !v.IsUsed &&
                        v.FailedAttempts < 5 &&
                        v.ExpiresAt > DateTime.UtcNow)
            .ExecuteUpdateAsync(setters => setters
                .SetProperty(v => v.IsUsed, true));

        if (updated != 1)
            return BadRequest(new { error = "Кодыг ашиглах боломжгүй." });

        user.PasswordHash = BCrypt.Net.BCrypt.HashPassword(r.NewPassword);
        user.TokenVersion++;
        await db.SaveChangesAsync();
        await transaction.CommitAsync();

        return Ok(new { message = "Нууц үг амжилттай шинэчлэгдлээ." });
    }

    [EnableRateLimiting("auth")]
    [HttpPost("login")]
    public async Task<IActionResult> Login(LoginRequest r)
    {
        var identifier = (r.Identifier ?? "").Trim();
        var email = identifier.ToLowerInvariant();

        var choiceAccounts = registrationOtp.ChoiceAccounts;
        var user = await db.Users.FirstOrDefaultAsync(u =>
            u.ClinicId == r.ClinicId && u.IsActive &&
            (u.Phone == identifier && (u.IsPhoneVerified || !choiceAccounts.Contains(u.Id)) ||
             u.Email == email && (u.IsEmailVerified || !choiceAccounts.Contains(u.Id))));

        if (user is null ||
            !BCrypt.Net.BCrypt.Verify(
                r.Password ?? "", user.PasswordHash))
            return Unauthorized(new
            {
                error = "Нэвтрэх мэдээлэл буруу эсвэл бүртгэл идэвхгүй байна"
            });

        return Ok(new AuthResponse(
            jwt.Create(user),
            user.Id,
            user.FullName,
            user.Role.ToString(),
            user.ClinicId
        ));
    }

    [Authorize]
    [HttpGet("me")]
    public IActionResult Me() => Ok(new
    {
        userId = User.FindFirst("sub")?.Value,
        name = User.FindFirst("name")?.Value,
        role = User.FindFirst("role")?.Value,
        clinicId = User.FindFirst("clinicId")?.Value
    });
}
