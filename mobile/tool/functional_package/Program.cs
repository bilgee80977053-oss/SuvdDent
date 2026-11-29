using System.Diagnostics;
using System.Globalization;
using System.Net;
using System.Net.NetworkInformation;
using System.Security.Cryptography;
using System.Security.Principal;
using System.Text;

Console.OutputEncoding = new UTF8Encoding(false);
using var stop = new CancellationTokenSource();
Console.CancelKeyPress += (_, e) => { e.Cancel = true; stop.Cancel(); };

Mutex? lockHandle = null;
var ownsLock = false;
Process? backend = null;
var started = false;
try
{
    var options = Options.Parse(args);
    var runtime = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "..", "runtime"));
    var dll = Path.Combine(runtime, "DentalApi.dll");
    if (!File.Exists(dll) || !File.Exists(Path.Combine(runtime, "wwwroot", "index.html")))
        throw new LaunchError("ZIP файлыг бүхэлд нь тусдаа хавтсанд задлаад START_FUNCTIONAL.cmd-ийг дахин ажиллуулна уу.");

    var identity = OperatingSystem.IsWindows()
        ? WindowsIdentity.GetCurrent().User?.Value ?? throw new LaunchError("Windows хэрэглэгчийг тодорхойлж чадсангүй.")
        : Environment.UserName; // Isolated packaging validation on Linux.
    var suffix = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(identity)));
    var lockName = (OperatingSystem.IsWindows() ? @"Global\" : "") + "SuvdDent.Functional." + suffix;
    lockHandle = new Mutex(false, lockName);
    try { ownsLock = lockHandle.WaitOne(0); }
    catch (AbandonedMutexException) { ownsLock = true; }
    if (!ownsLock)
        throw new LaunchError("[ALREADY_RUNNING] Энэ хэрэглэгчийн SuvdDent Functional аль хэдийн ажиллаж байна. Өмнөх цонх руу шилжинэ үү.");

    // A positive local IPv4 snapshot is actionable. No listener found does
    // not authorize startup; the owned Kestrel process must still bind.
    if (PositiveLoopbackListener(options.Port))
        throw PortBusy(options.Port);

    var data = ResolveDataDirectory(options);
    if (options.DemoCatalog)
        Console.WriteLine("Жишиг үйлчилгээний каталог ашиглана. Энэ нь бодит үнэ, эмнэлгийн мэдээлэл биш.");
    var path = Environment.ProcessPath;
    var dotnet = Path.GetFileNameWithoutExtension(path)?.Equals("dotnet", StringComparison.OrdinalIgnoreCase) == true
        ? path! : "dotnet";
    var start = new ProcessStartInfo(dotnet)
    {
        WorkingDirectory = runtime,
        UseShellExecute = false,
        RedirectStandardOutput = true,
        RedirectStandardError = true,
        CreateNoWindow = false
    };
    start.Environment.Remove("NEXORA_PG_TEST_CONNECTION");
    start.Environment.Remove("PGPASSWORD");
    foreach (var value in new[] { dll, "--functional-local", "--functional-port",
                                  options.Port.ToString(CultureInfo.InvariantCulture), "--functional-data-dir", data })
        start.ArgumentList.Add(value);
    if (options.DemoCatalog)
        start.ArgumentList.Add("--functional-demo-catalog");

    var ready = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
    backend = new Process { StartInfo = start };
    var marker = $"SUVDDENT FUNCTIONAL READY {options.Port}";
    // Never relay the child's stdout/stderr: they may have configuration,
    // contact, or credential diagnostics. Recognize only a fixed marker.
    backend.OutputDataReceived += (_, e) => { if (e.Data == marker) ready.TrySetResult(); };
    var diagnosticClosed = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
    var startupFailure = 0;
    backend.ErrorDataReceived += (_, e) =>
    {
        if (e.Data is null) diagnosticClosed.TrySetResult();
        else if (e.Data.StartsWith("SUVDDENT FUNCTIONAL STARTUP: [GMAIL_CONFIG]", StringComparison.Ordinal))
            Interlocked.CompareExchange(ref startupFailure, 1, 0);
        else if (e.Data.StartsWith("SUVDDENT FUNCTIONAL STARTUP: [LOCAL_DATA]", StringComparison.Ordinal))
            Interlocked.CompareExchange(ref startupFailure, 2, 0);
    };
    if (!backend.Start())
        throw new LaunchError("SuvdDent үйлчилгээг эхлүүлж чадсангүй.");
    started = true;
    backend.BeginOutputReadLine();
    backend.BeginErrorReadLine();
    var exited = backend.WaitForExitAsync();
    // Mutex ownership belongs to this thread. Use synchronous task waits here
    // (the redirected output is drained asynchronously by Process).
    _ = Task.WhenAny(ready.Task, exited, Task.Delay(TimeSpan.FromSeconds(40), stop.Token)).GetAwaiter().GetResult();
    stop.Token.ThrowIfCancellationRequested();
    if (!ready.Task.IsCompletedSuccessfully || backend.HasExited)
    {
        if (backend.HasExited)
        {
            // A fast failure may exit before stderr's asynchronous callback;
            // give the bounded reader a chance to see the safe category.
            _ = diagnosticClosed.Task.Wait(TimeSpan.FromSeconds(1));
            switch (Volatile.Read(ref startupFailure))
            {
                case 1: throw new LaunchError("[GMAIL_CONFIG] Gmail-ийн тохиргоо дутуу эсвэл буруу байна. "
                                              + ".NET User Secrets дахь Email:Username, Email:Password-ыг шалгана уу. "
                                              + "Нууц утгыг чат эсвэл консолд бүү нийтэл.");
                case 2: throw new LaunchError("[LOCAL_DATA] SuvdDent Functional-ийн тусдаа өгөгдлийн хавтсыг нээж чадсангүй. "
                                              + "Хавтасны эрх болон замыг шалгана уу; байгаа файлыг устгах хэрэггүй.");
            }
            if (PositiveLoopbackListener(options.Port))
                throw PortBusy(options.Port);
        }
        throw new LaunchError("Сервер бэлэн болсонгүй. .NET 10, сул порт болон localhost HTTPS гэрчилгээг шалгана уу.");
    }
    using var handler = new HttpClientHandler { UseProxy = false, AllowAutoRedirect = false };
    using var client = new HttpClient(handler) { Timeout = TimeSpan.FromSeconds(2) };
    var uri = new Uri($"https://localhost:{options.Port}/");
    var healthy = false;
    var deadline = Stopwatch.StartNew();
    while (!healthy && !backend.HasExited && deadline.Elapsed < TimeSpan.FromSeconds(12))
    {
        try
        {
            using var response = client.GetAsync(new Uri(uri, "health"), stop.Token).GetAwaiter().GetResult();
            healthy = response.StatusCode == HttpStatusCode.OK &&
                      response.Content.ReadAsStringAsync(stop.Token).GetAwaiter().GetResult().Trim() == "Healthy";
        }
        catch (HttpRequestException) { /* Never suppress certificate validation. */ }
        catch (TaskCanceledException) when (!stop.IsCancellationRequested) { }
        if (!healthy)
            Task.Delay(250, stop.Token).GetAwaiter().GetResult();
    }
    if (!healthy || backend.HasExited)
        throw new LaunchError("HTTPS /health батлагдсангүй. Гэрчилгээгээ dotnet dev-certs https --check командаар шалгана уу. Итгэмжлэх заавар README-д байна.");
    Console.WriteLine($"SuvdDent Functional: {uri.AbsoluteUri}");
    Console.WriteLine("Зогсоохдоо энэ цонхонд Ctrl+C дарна уу.");
    if (!options.NoBrowser)
    {
        using var browser = Process.Start(new ProcessStartInfo(uri.AbsoluteUri) { UseShellExecute = true });
    }
    exited.WaitAsync(stop.Token).GetAwaiter().GetResult();
    return backend.ExitCode == 0 ? 0 : throw new LaunchError("SuvdDent Functional зогссон байна. Эхлүүлэгчээ дахин ажиллуулна уу.");
}
catch (OperationCanceledException) when (stop.IsCancellationRequested)
{
    return 0;
}
catch (LaunchError error)
{
    Console.Error.WriteLine(error.Message);
    return 1;
}
catch
{
    Console.Error.WriteLine("SuvdDent Functional-ийг эхлүүлж чадсангүй. ZIP, порт, .NET 10 болон HTTPS гэрчилгээг шалгана уу.");
    return 1;
}
finally
{
    if (backend != null)
    {
        // Ctrl+C is shared with the .NET host. Give the **owned** process a
        // chance to shut down gracefully, and never stop a foreign listener.
        if (started)
        {
            try
            {
                if (!backend.HasExited && !backend.WaitForExit(stop.IsCancellationRequested ? 5000 : 500))
                {
                    backend.Kill();
                    backend.WaitForExit(4000);
                }
            }
            catch (InvalidOperationException) { }
            catch (System.ComponentModel.Win32Exception) { }
        }
        backend.Dispose();
    }
    if (ownsLock) lockHandle!.ReleaseMutex();
    lockHandle?.Dispose();
}

static bool PositiveLoopbackListener(int port)
{
    try
    {
        return IPGlobalProperties.GetIPGlobalProperties().GetActiveTcpListeners().Any(entry =>
            entry.Port == port && (entry.Address.Equals(IPAddress.Loopback) || entry.Address.Equals(IPAddress.Any) ||
                  entry.Address.IsIPv4MappedToIPv6 && entry.Address.MapToIPv4().Equals(IPAddress.Loopback)));
    }
    catch (NetworkInformationException) { return false; }
}

static LaunchError PortBusy(int port) => new(
    $"[PORT_IN_USE] {port} портыг өөр програм ашиглаж байна. Түүнийг хаахгүй. START_FUNCTIONAL.cmd -Port 7236 гэж сул порт сонгоно уу.");

static string ResolveDataDirectory(Options options)
{
    if (options.DataDirectory is { } temporary)
    {
        var root = Path.TrimEndingDirectorySeparator(Path.GetFullPath(Path.GetTempPath()));
        var resolved = Path.TrimEndingDirectorySeparator(Path.GetFullPath(temporary));
        if (!options.NoBrowser || !Path.IsPathFullyQualified(temporary) ||
            !string.Equals(Path.GetDirectoryName(resolved), root, OperatingSystem.IsWindows()
                ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal))
            throw new LaunchError("-DataDirectory нь зөвхөн -NoBrowser горимд системийн түр хавтасны шууд дэд хавтас байж болно.");
        var directory = Directory.CreateDirectory(resolved);
        if (directory.Attributes.HasFlag(FileAttributes.ReparsePoint) || directory.EnumerateFileSystemInfos().Any())
            throw new LaunchError("Тестийн өгөгдлийн шинэ, хоосон түр хавтас сонгоно уу.");
        return directory.FullName;
    }
    var appData = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
    if (!Path.IsPathFullyQualified(appData))
        throw new LaunchError("Хэрэглэгчийн LocalAppData хавтсыг олж чадсангүй.");
    var path = appData;
    foreach (var component in new[] { "SuvdDent", "Functional", options.DemoCatalog ? "data-sample" : "data" })
    {
        var directory = Directory.CreateDirectory(Path.Combine(path, component));
        if (directory.Attributes.HasFlag(FileAttributes.ReparsePoint))
            throw new LaunchError("Өгөгдлийн хавтас холбоос байна. Хувийн хадгалалтын хавтсаа шалгана уу.");
        path = directory.FullName;
    }
    return path;
}

sealed class LaunchError(string message) : Exception(message);

sealed record Options(int Port, bool NoBrowser, bool DemoCatalog, string? DataDirectory)
{
    public static Options Parse(string[] args)
    {
        var port = 7235;
        var noBrowser = false;
        var demo = false;
        string? directory = null;
        var used = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        for (var i = 0; i < args.Length; i++)
        {
            var option = args[i];
            if (!used.Add(option))
                throw new LaunchError("Эхлүүлэх тохиргоо давхар орсон байна.");
            switch (option.ToLowerInvariant())
            {
                case "-port":
                    if (++i >= args.Length || args[i].Length is < 1 or > 5 ||
                        args[i].Any(c => c < '0' || c > '9') ||
                        !int.TryParse(args[i], NumberStyles.None, CultureInfo.InvariantCulture, out port) || port is < 1024 or > 65535)
                        throw new LaunchError("Порт 1024–65535 хоорондох бүхэл тоо байх ёстой.");
                    break;
                case "-nobrowser":
                    noBrowser = true;
                    break;
                case "-democatalog":
                    demo = true;
                    break;
                case "-datadirectory":
                    if (++i >= args.Length) throw new LaunchError("-DataDirectory хавтас шаардлагатай.");
                    directory = args[i];
                    break;
                default:
                    throw new LaunchError("START_FUNCTIONAL.cmd [-Port 7235] [-NoBrowser] [-DemoCatalog]");
            }
        }
        return new Options(port, noBrowser, demo, directory);
    }
}
