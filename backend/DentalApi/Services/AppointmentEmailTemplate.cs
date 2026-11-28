using System.Globalization;
using System.Text.Encodings.Web;
using System.Text.Unicode;
using DentalApi.Data;
using DentalApi.Models;
using Microsoft.EntityFrameworkCore;

namespace DentalApi.Services;

public sealed record AppointmentEmailContent(string Subject, string Text, string Html);

internal static class AppointmentEmailTemplate
{
    internal const string DarkhanLocation = "Дархан-Уул, Дархан сум • төв салбар";
    private static readonly HtmlEncoder Html = HtmlEncoder.Create(UnicodeRanges.All);

    private static string Label(string? value, string fallback) => string.IsNullOrWhiteSpace(value)
        ? fallback
        : value.Trim().Replace('\r', ' ').Replace('\n', ' ');

    private static string LocalTime(DateTimeOffset start, string zone) =>
        TimeZoneInfo.ConvertTime(start, TimeZoneInfo.FindSystemTimeZoneById(zone))
            .ToString("yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture);

    internal static async Task<AppointmentEmailContent> BuildAsync(AppDbContext db, Appointment booking,
        NotificationEvent kind, string patientName, CancellationToken ct)
    {
        var clinic = await db.Clinics.Where(c => c.Id == booking.ClinicId)
            .Select(c => new { c.Name, c.AddressLine }).SingleAsync(ct);
        var doctor = await db.DoctorProfiles.Where(d => d.Id == booking.DoctorProfileId &&
                d.ClinicId == booking.ClinicId && d.User.ClinicId == booking.ClinicId)
            .Select(d => d.User.FullName).SingleOrDefaultAsync(ct);
        var service = await db.Services.Where(s => s.Id == booking.ServiceId && s.ClinicId == booking.ClinicId)
            .Select(s => s.Name).SingleOrDefaultAsync(ct);
        var previous = kind == NotificationEvent.Confirmed
            ? await (from move in db.AppointmentReschedules
                     join source in db.Appointments on new { move.ClinicId, Id = move.SourceId }
                         equals new { source.ClinicId, source.Id }
                     where move.ClinicId == booking.ClinicId && move.ReplacementId == booking.Id &&
                         source.PatientId == booking.PatientId
                     select new { source.StartUtc, source.ClinicTimeZoneIdSnapshot }).SingleOrDefaultAsync(ct)
            : null;

        // This known Darkhan showroom label is also used by the academic clinic. Real
        // clinics with a configured address keep their own address, not another tenant's.
        var address = string.Equals(clinic.Name?.Trim(), "Дархан-Уул • Suvd Dent", StringComparison.Ordinal)
            ? DarkhanLocation
            : Label(clinic.AddressLine, "Салбарын хаягийг аппын захиалгын мэдээллээс шалгана уу.");

        return Render(kind, booking.Id, patientName, doctor, service, address,
            LocalTime(booking.StartUtc, booking.ClinicTimeZoneIdSnapshot),
            previous is null ? null : LocalTime(previous.StartUtc, previous.ClinicTimeZoneIdSnapshot));
    }

    internal static AppointmentEmailContent Render(NotificationEvent kind, int reference, string? patient,
        string? doctor, string? service, string location, string localStart, string? previousLocalStart)
    {
        var (title, status, guide) = kind == NotificationEvent.Cancelled
            ? ("Цагийн захиалга цуцлагдлаа", "Цуцлагдсан",
                "Та энэ цагт ирэх шаардлагагүй. Шинээр цаг авах бол SuvdDent аппын «Цаг захиалах» хэсгийг нээнэ үү.")
            : previousLocalStart is not null
                ? ("Цагийн захиалга шилжлээ", "Шинэ цаг баталгаажсан",
                    "Өмнөх цаг хүчингүй болсон. Шинэ цагтаа 10 минутын өмнө ирнэ үү.")
                : ("Цагийн захиалга баталгаажлаа", "Баталгаажсан",
                    "Цагтаа 10 минутын өмнө ирнэ үү. Өөрчлөх эсвэл цуцлах бол SuvdDent аппын «Миний цаг» хэсгийг нээнэ үү.");

        var name = Label(patient, "үйлчлүүлэгч");
        var rows = new List<(string Label, string Value)>
        {
            ("Захиалгын дугаар", "#" + reference.ToString(CultureInfo.InvariantCulture)),
            ("Үйлчилгээ", Label(service, "Аппаас шалгана уу")),
            ("Эмч", Label(doctor, "Аппаас шалгана уу"))
        };
        if (previousLocalStart is not null) rows.Add(("Өмнөх цаг", previousLocalStart));
        rows.Add((kind == NotificationEvent.Cancelled ? "Цуцлагдсан цаг" : "Огноо, цаг", localStart));
        rows.Add(("Байршил", location));
        rows.Add(("Төлөв", status));
        var subject = "SuvdDent | " + title;
        const string footer = "Энэ нь автомат мэдэгдэл. Аппын «Миний цаг» хэсгээс хамгийн сүүлийн төлөвийг шалгана уу.";
        var text = title + "\n\nСайн байна уу, " + name + "!\n\n" +
            string.Join("\n", rows.Select(row => row.Label + ": " + row.Value)) + "\n\n" + guide + "\n\n" + footer;

        var table = string.Join("", rows.Select(row => $"""
            <tr><td style="padding:10px 12px;border-bottom:1px solid #dce6f2;color:#405674;font-size:14px;">{Html.Encode(row.Label)}</td>
            <td style="padding:10px 12px;border-bottom:1px solid #dce6f2;color:#122746;font-size:14px;font-weight:600;overflow-wrap:anywhere;word-break:break-word;">{Html.Encode(row.Value)}</td></tr>
            """));
        var markup = $"""
            <!doctype html>
            <html lang="mn"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>{Html.Encode(title)}</title></head>
            <body style="margin:0;padding:0;background:#eef3fa;color:#122746;font-family:Arial,Helvetica,sans-serif;">
            <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="background:#eef3fa;"><tr>
            <td align="center" style="padding:16px 10px;">
            <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="max-width:560px;background:#ffffff;border-radius:14px;overflow:hidden;">
            <tr><td style="padding:23px 22px;background:#102949;color:#ffffff;">
            <strong style="font-size:23px;letter-spacing:.3px;">SuvdDent</strong><br>
            <span style="font-size:13px;line-height:24px;color:#dce9f8;">Шүдний эмнэлгийн цагийн мэдэгдэл</span></td></tr>
            <tr><td style="padding:22px;font-size:15px;line-height:1.6;">
            <h1 style="margin:0 0 8px;font-size:25px;line-height:1.25;color:#102949;">{Html.Encode(title)}</h1>
            <p style="margin:0 0 18px;">Сайн байна уу, <strong>{Html.Encode(name)}</strong>!</p>
            <table width="100%" cellspacing="0" cellpadding="0" aria-label="Захиалгын мэдээлэл" style="background:#f0f5fb;border-radius:10px;">{table}</table>
            <p style="margin:18px 0 0;">{Html.Encode(guide)}</p></td></tr>
            <tr><td style="padding:14px 22px;background:#f4f7fb;color:#405674;font-size:12px;line-height:1.5;">{Html.Encode(footer)}</td></tr>
            </table></td></tr></table></body></html>
            """;
        return new(subject, text, markup);
    }
}
