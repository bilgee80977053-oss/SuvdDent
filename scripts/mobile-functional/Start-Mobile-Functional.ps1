[CmdletBinding()]
param(
    [switch] $LocalOnly,
    [switch] $UseEnvironmentSmtp,
    [string] $DataDirectory,
    [string] $AllowedRecipient,
    [ValidateRange(1024, 65535)] [int] $GatewayPort = 7359,
    [ValidateRange(1024, 65535)] [int] $BackendPort = 5020,
    [ValidateSet("http2", "quic", "auto")] [string] $TunnelProtocol = "http2"
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Get-LocalCommand([string] $Name) {
    $commands = @(Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue)
    if ($commands.Count -eq 0) { throw "Шаардлагатай програм олдсонгүй: $Name. Автоматаар суулгахгүй." }
    return $commands[0].Source
}


# Read only the Email keys of the already-configured DentalApi .NET User Secrets.
# Never echo values, include them in arguments, write copies, or pass them to Node/cloudflared.
function Get-FunctionalSmtpSettings {
    try {
        if ($UseEnvironmentSmtp) {
            $username = [Environment]::GetEnvironmentVariable('SUVD_MOBILE_GMAIL_USERNAME')
            $password = [Environment]::GetEnvironmentVariable('SUVD_MOBILE_GMAIL_APP_PASSWORD')
            $from = [Environment]::GetEnvironmentVariable('SUVD_MOBILE_GMAIL_FROM')
        } else {
            $appData = [Environment]::GetFolderPath('ApplicationData')
            if (-not $appData) { throw 'Missing profile' }
            $configPath = Join-Path $appData 'Microsoft\UserSecrets\575b0623-3403-42ee-a115-4fe7c2a73491\secrets.json'
            $json = Get-Content -LiteralPath $configPath -Raw -Encoding UTF8 | ConvertFrom-Json
            $values = @{}
            foreach ($p in $json.PSObject.Properties) {
                if ($p.Name -in @('Email:Host','Email:Port','Email:Username','Email:Password','Email:From')) {
                    $values[$p.Name] = [string] $p.Value
                } elseif ($p.Name -ieq 'Email' -and $null -ne $p.Value) {
                    foreach ($v in $p.Value.PSObject.Properties) {
                        if ($v.Name -in @('Host','Port','Username','Password','From')) { $values['Email:' + $v.Name] = [string] $v.Value }
                    }
                }
            }
            if ($values['Email:Host'] -ine 'smtp.gmail.com' -or $values['Email:Port'] -cne '587') { throw 'Gmail configuration mismatch' }
            $username = $values['Email:Username']
            $password = $values['Email:Password']
            $from = $values['Email:From']
        }
        if ($null -eq $username -or $null -eq $password) { throw 'Incomplete Gmail configuration' }
        $username = $username.Trim()
        $password = $password.Replace(' ', '')
        if ($username -notmatch '^[^\s@<>]+@[^\s@<>]+\.[^\s@<>]+$' -or $password -cnotmatch '^[A-Za-z0-9]{16}$') {
            throw 'Invalid Gmail configuration'
        }
        if ($from) {
            $from = $from.Trim()
            if ($from -ine $username) { throw 'Sender must match Gmail credential' }
        } else { $from = $username }
        $settings = @{
            SUVD_MOBILE_GMAIL_USERNAME = $username
            SUVD_MOBILE_GMAIL_APP_PASSWORD = $password
            SUVD_MOBILE_GMAIL_FROM = $from
        }
        if ($AllowedRecipient) {
            $address = $AllowedRecipient.Trim()
            if ($address -notmatch '^[^\s@<>]+@[^\s@<>]+\.[^\s@<>]+$') { throw 'Invalid recipient allowlist' }
            $settings.SUVD_MOBILE_ALLOWED_EMAIL = $address
        }
        return $settings
    } catch {
        throw '[SMTP_CONFIG] Gmail тохиргоо олдсонгүй эсвэл шаардлага хангахгүй. README_MN.md дахь User Secrets тохиргоог нууц утга хэвлэлгүй шалгана уу.'
    }
}

function New-DemoSecret {
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $bytes = New-Object byte[] 24
        $rng.GetBytes($bytes)
        return ([BitConverter]::ToString($bytes)).Replace('-', '').ToLowerInvariant()
    } finally { $rng.Dispose() }
}

# Never pass the calling terminal's SMTP/JWT/connection strings, .NET User
# Secrets directory, Node preload settings or cloudflared account settings.
function Start-DemoProcess([string] $Executable, [string[]] $Arguments, [hashtable] $Settings = @{}, [string] $WorkingDirectory = $session) {
    $info = New-Object System.Diagnostics.ProcessStartInfo
    $info.FileName = $Executable
    $quoted = foreach ($argument in $Arguments) {
        if ($argument.IndexOfAny([char[]] @('"', [char] 0, [char] 10, [char] 13)) -ge 0 -or $argument.EndsWith('\')) {
            throw 'Ажиллуулах файлын зам буруу байна.'
        }
        '"' + $argument + '"'
    }
    $info.Arguments = $quoted -join ' '
    $info.WorkingDirectory = $WorkingDirectory
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.EnvironmentVariables.Clear()
    foreach ($name in @('SystemRoot', 'WINDIR', 'ComSpec')) {
        $value = [Environment]::GetEnvironmentVariable($name)
        if ($value) { $info.EnvironmentVariables[$name] = $value }
    }
    foreach ($name in @('HOME', 'USERPROFILE', 'APPDATA', 'LOCALAPPDATA', 'TEMP', 'TMP', 'DOTNET_CLI_HOME', 'XDG_CONFIG_HOME')) {
        $info.EnvironmentVariables[$name] = $session
    }
    $childSettings = @($Settings.Keys)
    foreach ($name in $childSettings) { $info.EnvironmentVariables[$name] = [string] $Settings[$name] }
    $child = New-Object System.Diagnostics.Process
    $child.StartInfo = $info
    $children.Add($child)
    try {
        if (-not $child.Start()) { throw 'Ажиллуулах дэд процесс эхэлсэнгүй.' }
    } finally {
        foreach ($name in $childSettings) { [void] $info.EnvironmentVariables.Remove($name) }
    }
    try { $job.Add($child.Handle) } catch {
        if ($child.HasExited -and $child.ExitCode -eq 0 -and $Arguments[0] -ceq $qrWriter) {
            return [pscustomobject] @{ Process = $child; Streams = @() }
        }
        try { if (-not $child.HasExited) { $child.Kill() } } catch { }
        throw 'Windows Job Object-д дэд процессыг хамгаалж чадсангүй; эхлүүлээгүй.'
    }
    return [pscustomobject] @{
        Process = $child
        Streams = @(
            @{ Stream = $child.StandardOutput; Pending = $child.StandardOutput.ReadLineAsync() }
            @{ Stream = $child.StandardError; Pending = $child.StandardError.ReadLineAsync() }
        )
    }
}

function Read-DemoOutput($Child) {
    foreach ($stream in $Child.Streams) {
        # Bound each poll so a noisy process cannot starve owned-process checks.
        for ($i = 0; $i -lt 128 -and $null -ne $stream.Pending -and $stream.Pending.IsCompleted; $i++) {
            $line = $stream.Pending.GetAwaiter().GetResult()
            if ($null -eq $line) { $stream.Pending = $null; break }
            $stream.Pending = $stream.Stream.ReadLineAsync()
            $line
        }
    }
}

function Assert-ChildAlive($Child, [string] $Label) {
    if ($Child.Process.HasExited) { throw "$Label зогслоо (код $($Child.Process.ExitCode))." }
}

function Assert-PortUnused([int] $Port) {
    $probe = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, $Port)
    try {
        $probe.ExclusiveAddressUse = $true
        $probe.Start()
    } catch { throw "[PORT_IN_USE] 127.0.0.1:$Port порт ашиглагдаж байна эсвэл нээх боломжгүй. Өөр порт сонгоно уу. Өөр програмыг зогсоогоогүй." }
    finally { $probe.Stop() }
}

# Return allowlisted stages only. Never print response bodies, headers or exception messages.
function Get-DemoHttpFailure($ErrorRecord, [string] $Stage) {
    $ex = $ErrorRecord.Exception
    while ($ex -and -not ($ex -is [Net.WebException])) { $ex = $ex.InnerException }
    if (-not $ex) { return "$Stage`_REQUEST_OR_PAYLOAD" }
    if ($ex.Response) {
        try { return "$Stage`_HTTP_$([int] $ex.Response.StatusCode)" }
        finally { $ex.Response.Dispose() }
    }
    return "$Stage`_$($ex.Status)"
}

function Get-DemoHttpRequest([string] $Url) {
    $request = [Net.HttpWebRequest]::Create($Url)
    $request.AllowAutoRedirect = $false
    $request.Proxy = $null
    $request.Timeout = 4500
    $request.ReadWriteTimeout = 4500
    $request.AutomaticDecompression = [Net.DecompressionMethods]::GZip -bor [Net.DecompressionMethods]::Deflate
    return $request
}

function Test-DemoReady([string] $Url, [string] $ProofToken) {
    $response = $null
    $reader = $null
    try {
        $request = Get-DemoHttpRequest ($Url + '/__mobile_demo/health')
        $request.Headers['X-SuvdDent-Demo-Proof'] = $ProofToken
        $response = $request.GetResponse()
        if ([int] $response.StatusCode -ne 200) { return "HEALTH_HTTP_$([int] $response.StatusCode)" }
        if ($response.Headers['X-SuvdDent-Demo-Proof'] -cne $ProofToken) { return 'HEALTH_PROOF_MISMATCH' }
        $reader = New-Object IO.StreamReader ($response.GetResponseStream())
        $buffer = New-Object char[] 512
        $read = $reader.ReadBlock($buffer, 0, 512)
        if ($read -le 0 -or $read -ge 512) { return 'HEALTH_BODY_SIZE' }
        $payload = (-join $buffer[0..($read - 1)]) | ConvertFrom-Json
        if ($payload.service -cne 'suvddent-mobile-demo' -or $payload.ready -isnot [bool] -or -not $payload.ready) {
            return 'HEALTH_BODY_MISMATCH'
        }
        return 'OK'
    } catch { return (Get-DemoHttpFailure $_ 'HEALTH') }
    finally {
        if ($reader) { $reader.Dispose() }
        if ($response) { $response.Dispose() }
    }
}

function Test-DemoLanding([string] $Url) {
    $response = $null
    $reader = $null
    try {
        $request = Get-DemoHttpRequest ($Url + '/')
        $response = $request.GetResponse()
        if ([int] $response.StatusCode -ne 200) { return "LANDING_HTTP_$([int] $response.StatusCode)" }
        if ($response.ContentType -notlike 'text/html*') { return 'LANDING_CONTENT_TYPE' }
        $reader = New-Object IO.StreamReader ($response.GetResponseStream())
        $buffer = New-Object char[] 8192
        $read = $reader.ReadBlock($buffer, 0, 8192)
        if ($read -le 0 -or $read -ge 8192) { return 'LANDING_BODY_SIZE' }
        $body = -join $buffer[0..($read - 1)]
        if (-not $body.Contains('action="/__mobile_demo/access"') -or -not $body.Contains('name="pin"')) {
            return 'LANDING_PIN_FORM_MISSING'
        }
        return 'OK'
    } catch { return (Get-DemoHttpFailure $_ 'LANDING') }
    finally {
        if ($reader) { $reader.Dispose() }
        if ($response) { $response.Dispose() }
    }
}

function Read-TunnelStatus($Child, [hashtable] $State) {
    $urlPattern = '^.*?\|\s+(https://[a-z0-9](?:[a-z0-9-]{1,61}[a-z0-9])?\.trycloudflare\.com)\s+\|\s*$'
    foreach ($line in (Read-DemoOutput $Child)) {
        if ($line -cmatch $urlPattern) {
            if ($State.Url -and $State.Url -cne $Matches[1]) { throw '[TUNNEL_MULTIPLE_URLS] Нэгээс олон түр URL ирсэн тул QR үүсгээгүй.' }
            $State.Url = $Matches[1]
        }
        if ($line -match 'Registered tunnel connection') { $State.Registered = $true }
        if ($line -match 'no such host|failed to look up|lookup .* on .*dial') { $State.Failure = 'EDGE_DNS' }
        elseif ($line -match 'failed to dial a quic connection|handshake did not complete') { $State.Failure = 'EDGE_QUIC' }
        elseif ($line -match 'dial tcp|Unable to establish connection with Cloudflare edge') { $State.Failure = 'EDGE_TCP' }
        elseif ($line -match 'certificate|TLS handshake') { $State.Failure = 'EDGE_TLS' }
    }
}

$children = New-Object 'System.Collections.Generic.List[System.Diagnostics.Process]'
$session = $null
$mutex = $null
$job = $null
$hasLock = $false
$exitCode = 0
$tunnel = $null
try {
    if ($BackendPort -eq $GatewayPort) { throw 'BackendPort болон GatewayPort өөр байх ёстой.' }
    if ($env:OS -ne 'Windows_NT') { throw 'Энэ ажиллуулагч зөвхөн Windows-д ажиллана.' }
    $mutex = [System.Threading.Mutex]::new($false, 'Local\SuvdDent.MobileFunctional.v1')
    try { $hasLock = $mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $hasLock = $true }
    if (-not $hasLock) { throw '[ALREADY_RUNNING] SuvdDent Mobile Functional аль хэдийн ажиллаж байна.' }

    $root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
    $runtime = Join-Path $root 'runtime'
    $backendDll = Join-Path $runtime 'DentalApi.dll'
    $web = Join-Path $root 'web'
    $gatewayFile = Join-Path $PSScriptRoot 'gateway.mjs'
    $qrWriter = Join-Path $PSScriptRoot 'write-qr.mjs'
    foreach ($file in @($backendDll, (Join-Path $web 'index.html'), (Join-Path $web 'main.dart.js'), $gatewayFile, $qrWriter, (Join-Path $PSScriptRoot 'OwnedJob.cs'))) {
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw 'Mobile Demo ZIP-ийг бүхэлд нь шинэ хавтсанд задлаад START_MOBILE_FUNCTIONAL.cmd ажиллуулна уу.' }
    }
    $dotnet = Get-LocalCommand 'dotnet.exe'
    $node = Get-LocalCommand 'node.exe'
    if (-not $LocalOnly) { $cloudflared = Get-LocalCommand 'cloudflared.exe' }

    if (-not ('SuvdDent.MobileDemo.OwnedJob' -as [type])) {
        Add-Type -Path (Join-Path $PSScriptRoot 'OwnedJob.cs')
    }
    $job = [SuvdDent.MobileDemo.OwnedJob]::new()
    Assert-PortUnused $BackendPort
    Assert-PortUnused $GatewayPort
    $profileRoot = [Environment]::GetFolderPath('LocalApplicationData')
    if (-not $profileRoot) { throw 'LocalAppData хавтас олдсонгүй.' }
    $session = Join-Path $profileRoot ('SuvdDent\MobileFunctional\sessions\' + (New-DemoSecret))
    [void] [IO.Directory]::CreateDirectory($session)
    if (-not $DataDirectory) { $DataDirectory = Join-Path $profileRoot 'SuvdDent\MobileFunctional\data' }
    $DataDirectory = [IO.Path]::GetFullPath($DataDirectory)
    $smtp = Get-FunctionalSmtpSettings
    try {
        $backend = Start-DemoProcess -Executable $dotnet -Arguments @(
            $backendDll, '--functional-mobile-server', '--functional-port', "$BackendPort",
            '--functional-data-dir', $DataDirectory, '--functional-demo-catalog'
        ) -Settings $smtp -WorkingDirectory $runtime
    } finally { $smtp.Clear(); $smtp = $null }
    $backendReady = $false
    $backendDiagnostic = 'API_RUNTIME_EXIT'
    $backendDeadline = [DateTime]::UtcNow.AddSeconds(45)
    do {
        foreach ($line in (Read-DemoOutput $backend)) {
            if ($line -ceq "SUVDDENT MOBILE FUNCTIONAL READY $BackendPort") { $backendReady = $true }
            if ($line -cmatch '^SUVDDENT FUNCTIONAL STARTUP: \[(GMAIL_CONFIG|LOCAL_DATA)\]') {
                $backendDiagnostic = $Matches[1]
            }
        }
        if ($backend.Process.HasExited) {
            $code = $backend.Process.ExitCode
            throw "[$backendDiagnostic] Functional API эхлээгүй (код $code). README_MN.md дахь .NET, Gmail эсвэл тусгаарласан сангийн тохиргоог шалгана уу."
        }
        if (-not $backendReady) { Start-Sleep -Milliseconds 100 }
    } until ($backendReady -or [DateTime]::UtcNow -ge $backendDeadline)
    if (-not $backendReady) { throw 'Mobile Demo API бэлэн болсонгүй. .NET 10 ASP.NET Core Runtime эсвэл портоо шалгана уу.' }

    $pin = New-DemoSecret
    $proof = New-DemoSecret
    $originFile = Join-Path $session 'active-origin.txt'
    $gatewaySettings = @{
        SUVDDENT_DEMO_WEB = $web
        SUVDDENT_DEMO_FUNCTIONAL = '1'
        SUVDDENT_DEMO_BACKEND_PORT = $BackendPort
        SUVDDENT_DEMO_GATEWAY_PORT = $GatewayPort
        SUVDDENT_DEMO_PIN = $pin
        SUVDDENT_DEMO_PROOF = $proof
    }
    if ($LocalOnly) { $gatewaySettings['SUVDDENT_DEMO_LOCAL_ONLY'] = '1' }
    else { $gatewaySettings['SUVDDENT_DEMO_ORIGIN_FILE'] = $originFile }

    # Reserve the port by listening with our deny-all gateway BEFORE connecting
    # the tunnel, so an unrelated localhost web service is never the target.
    $gateway = Start-DemoProcess $node @($gatewayFile) $gatewaySettings
    $bound = $false
    $deadline = [DateTime]::UtcNow.AddSeconds(25)
    do {
        Assert-ChildAlive $gateway 'Mobile Demo gateway'
        Assert-ChildAlive $backend 'Mobile Demo API'
        [void] (Read-DemoOutput $backend)
        foreach ($line in (Read-DemoOutput $gateway)) {
            if ($line -ceq 'SUVDDENT MOBILE GATEWAY BOUND') { $bound = $true }
        }
        if (-not $bound) { Start-Sleep -Milliseconds 125 }
    } until ($bound -or [DateTime]::UtcNow -ge $deadline)
    if (-not $bound) { throw 'Mobile Demo gateway өөрийн портыг нээж чадсангүй. Cloudflare эхлүүлээгүй.' }

    $loopback = "http://127.0.0.1:$GatewayPort"
    $url = $loopback
    $tunnelState = @{ Url = $null; Registered = $false; Failure = 'EDGE_UNKNOWN' }
    if (-not $LocalOnly) {
        Write-Host "Түр нийтийн HTTPS холбоос бэлтгэж байна ($TunnelProtocol). Бодит Gmail ажиллана. Зөвшөөрсөн хаяг, зохиомол нэр, утас л ашиглаарай."
        # Explicit transport avoids waiting for a blocked QUIC/UDP path. Still encrypted to the edge.
        $config = Join-Path $session 'mobile-tunnel.yml'
        [IO.File]::WriteAllText($config, '{}')
        $tunnel = Start-DemoProcess $cloudflared @('tunnel', '--no-autoupdate', '--config', $config, '--protocol', $TunnelProtocol, '--url', $loopback)
        $deadline = [DateTime]::UtcNow.AddSeconds(75)
        do {
            Read-TunnelStatus $tunnel $tunnelState
            if ($tunnel.Process.HasExited) {
                throw "[TUNNEL_EXIT] Cloudflare зогслоо. Төлөв: $($tunnelState.Failure). QR үүсгээгүй."
            }
            Assert-ChildAlive $gateway 'Mobile Demo gateway'
            [void] (Read-DemoOutput $gateway)
            Assert-ChildAlive $backend 'Mobile Demo API'
            [void] (Read-DemoOutput $backend)
            if (-not ($tunnelState.Url -and $tunnelState.Registered)) { Start-Sleep -Milliseconds 200 }
        } until (($tunnelState.Url -and $tunnelState.Registered) -or [DateTime]::UtcNow -ge $deadline)
        if (-not $tunnelState.Url) { throw "[TUNNEL_NO_URL] Cloudflare HTTPS хаяг олгоогүй. Төлөв: $($tunnelState.Failure). QR үүсгээгүй." }
        if (-not $tunnelState.Registered) { throw "[TUNNEL_NOT_REGISTERED] Cloudflare хаяг олгосон ч edge холболт бүртгэгдээгүй. Төлөв: $($tunnelState.Failure). QR үүсгээгүй." }
        $url = $tunnelState.Url
        $pendingOrigin = $originFile + '.pending'
        [IO.File]::WriteAllText($pendingOrigin, $url, [Text.Encoding]::ASCII)
        [IO.File]::Move($pendingOrigin, $originFile)
        Write-Host 'Cloudflare edge бүртгэгдсэн. Нийтийн HTTPS-ийг шалгаж байна.'
    }

    # Windows PowerShell 5.1 may otherwise choose older TLS on some hosts.
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $verified = $false
    $probeStatus = 'NOT_CHECKED'
    $deadline = [DateTime]::UtcNow.AddSeconds($(if ($LocalOnly) { 45 } else { 75 }))
    do {
        Assert-ChildAlive $gateway 'Mobile Demo gateway'
        Assert-ChildAlive $backend 'Mobile Demo API'
        [void] (Read-DemoOutput $gateway)
        [void] (Read-DemoOutput $backend)
        if ($tunnel) {
            Assert-ChildAlive $tunnel 'Cloudflare Quick Tunnel'
            Read-TunnelStatus $tunnel $tunnelState
        }
        $probeStatus = Test-DemoReady $url $proof
        if ($probeStatus -ceq 'OK') { $probeStatus = Test-DemoLanding $url }
        $verified = $probeStatus -ceq 'OK'
        if (-not $verified) { Start-Sleep -Milliseconds 500 }
    } until ($verified -or [DateTime]::UtcNow -ge $deadline)
    if (-not $verified) { throw "[VERIFY_$probeStatus] HTTPS/үйлчилгээ баталгаажаагүй. QR үүсгээгүй; түр процессуудыг хааж байна." }

    if ($tunnel) {
        $renderer = Start-DemoProcess $node @($qrWriter, ($url + '/'), $session)
        if (-not $renderer.Process.WaitForExit(10000) -or $renderer.Process.ExitCode -ne 0) {
            throw 'QR файл үүссэнгүй; түр үйлчилгээг хааж байна.'
        }
        Assert-ChildAlive $gateway 'Mobile Demo gateway'
        Assert-ChildAlive $tunnel 'Cloudflare Quick Tunnel'
        Assert-ChildAlive $backend 'Mobile Demo API'
        Write-Host "QR (PNG): $(Join-Path $session 'SuvdDent_Mobile_TEMPORARY_QR.png')"
        Write-Host "QR (SVG): $(Join-Path $session 'SuvdDent_Mobile_TEMPORARY_QR.svg')"
    } else { Write-Host 'Дотоод горим: Cloudflare ашиглаагүй, QR үүсгээгүй.' }
    Write-Host "SuvdDent Mobile Functional: $url/"
    Write-Host "Түр нэвтрэх код: $pin"
    Write-Host 'Код QR-д ороогүй. Зөвхөн зөвшөөрсөн хүнтэй тусад нь хуваалцаарай. Түр QR-ийг постерт бүү хэвлэ. Туршилт дуусахад Ctrl+C дарна уу. Холбоосын дээд хугацаа 4 цаг.'
    $deadline = [DateTime]::UtcNow.AddHours(4)
    while ([DateTime]::UtcNow -lt $deadline) {
        Assert-ChildAlive $backend 'Mobile Demo API'
        Assert-ChildAlive $gateway 'Mobile Demo gateway'
        [void] (Read-DemoOutput $backend)
        [void] (Read-DemoOutput $gateway)
        if ($tunnel) {
            Assert-ChildAlive $tunnel 'Cloudflare Quick Tunnel'
            [void] (Read-DemoOutput $tunnel)
        }
        Start-Sleep -Milliseconds 400
    }
} catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
    $exitCode = 1
} finally {
    # Only Process handles created by this launcher; never reuse external PIDs.
    # Stop tunnel first (then gateway/backend) before deleting our own session.
    if ($tunnel) {
        try {
            if (-not $tunnel.Process.HasExited) { $tunnel.Process.Kill(); [void] $tunnel.Process.WaitForExit(5000) }
        } catch { }
    }
    foreach ($index in ($children.Count - 1)..0) {
        if ($index -lt 0 -or $index -ge $children.Count) { continue }
        $owned = $children[$index]
        try {
            if (-not $owned.HasExited) { $owned.Kill(); [void] $owned.WaitForExit(5000) }
        } catch { } finally { $owned.Dispose() }
    }
    if ($job) { $job.Dispose() }
    if ($session) { Remove-Item -LiteralPath $session -Recurse -Force -ErrorAction SilentlyContinue }
    if ($hasLock) { $mutex.ReleaseMutex() }
    if ($mutex) { $mutex.Dispose() }
}
exit $exitCode
