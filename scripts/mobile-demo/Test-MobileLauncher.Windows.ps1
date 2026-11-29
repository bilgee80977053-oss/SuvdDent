[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)] [string] $PackageRoot
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($env:OS -ne 'Windows_NT') { throw 'This smoke requires native Windows.' }

$package = (Resolve-Path -LiteralPath $PackageRoot).Path
$script = Join-Path $package 'scripts\mobile-demo\Start-Mobile.ps1'
$windowsPowerShell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$tokens = $parseErrors = $null
[void] [System.Management.Automation.Language.Parser]::ParseFile($script, [ref] $tokens, [ref] $parseErrors)
if ($parseErrors.Count -ne 0) { throw ($parseErrors | ForEach-Object { $_.Message }) }
Write-Host 'Windows PowerShell AST parse passed.'

function New-LoopbackListener {
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    $listener.ExclusiveAddressUse = $true
    $listener.Start()
    return $listener
}
function Get-FreePort {
    # Distinct automatic ports avoid assumptions about the runner configuration.
    $listener = New-LoopbackListener
    try { return $listener.LocalEndpoint.Port } finally { $listener.Stop() }
}
function Start-Launcher([int] $WebPort, [int] $ApiPort) {
    if ($script.IndexOf('"') -ge 0) { throw 'Unexpected package path.' }
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $windowsPowerShell
    $start.Arguments = "-NoLogo -NoProfile -NonInteractive -File `"$script`" -LocalOnly -GatewayPort $WebPort -BackendPort $ApiPort"
    $start.WorkingDirectory = $package
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardError = $true
    $start.RedirectStandardOutput = $true
    $process = [Diagnostics.Process]::Start($start)
    $children.Add($process)
    return [pscustomobject] @{ Process = $process; Out = $process.StandardOutput.ReadToEndAsync(); Err = $process.StandardError.ReadToEndAsync() }
}
function Assert-Refused($Run, [string] $Marker) {
    if (-not $Run.Process.WaitForExit(20000)) { throw "Launcher did not refuse $Marker within 20 seconds." }
    $text = $Run.Out.GetAwaiter().GetResult() + $Run.Err.GetAwaiter().GetResult()
    if ($Run.Process.ExitCode -eq 0 -or -not $text.Contains($Marker)) {
        # Never print child output: a mistaken launch might have printed a demo PIN.
        throw "Launcher failed to report $Marker (exit $($Run.Process.ExitCode))."
    }
}
function Read-LocalLanding([int] $Port) {
    $response = $null
    try {
        $request = [Net.WebRequest]::Create("http://127.0.0.1:$Port/")
        $request.Proxy = $null
        $request.AllowAutoRedirect = $false
        $request.Timeout = 1500
        $response = $request.GetResponse()
        if ([int] $response.StatusCode -ne 200) { return $false }
        $reader = [IO.StreamReader]::new($response.GetResponseStream())
        try { return $reader.ReadToEnd().Contains('action="/__mobile_demo/access"') }
        finally { $reader.Dispose() }
    } catch { return $false }
    finally { if ($response) { $response.Dispose() } }
}
function Test-Listening([int] $Port) {
    return @([Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners() |
        Where-Object { $_.Port -eq $Port }).Count -ne 0
}

$children = [Collections.Generic.List[Diagnostics.Process]]::new()
$foreign = $null
try {
    $foreign = New-LoopbackListener
    $preExistingPort = $foreign.LocalEndpoint.Port
    $busy = Start-Launcher $preExistingPort (Get-FreePort)
    Assert-Refused $busy '[PORT_IN_USE]'
    $client = [Net.Sockets.TcpClient]::new()
    try {
        $client.Connect([Net.IPAddress]::Loopback, $preExistingPort)
        $accepted = $foreign.AcceptTcpClient()
        $accepted.Dispose()
    } finally { $client.Dispose() }
    Write-Host 'Busy port refusal preserved the unrelated listener.'

    do { $webPort = Get-FreePort; $apiPort = Get-FreePort } until ($webPort -ne $apiPort)
    $active = Start-Launcher $webPort $apiPort
    $readyBy = [DateTime]::UtcNow.AddSeconds(100)
    while (-not (Read-LocalLanding $webPort)) {
        if ($active.Process.HasExited) {
            $output = $active.Out.GetAwaiter().GetResult() + $active.Err.GetAwaiter().GetResult()
            $diagnostic = [regex]::Match($output, '\[API_(?:MANIFEST_MISSING|FIXTURE_STARTUP|RUNTIME_EXIT)\]').Value
            throw "Launcher exited before landing (code $($active.Process.ExitCode)). Safe diagnostic: $diagnostic"
        }
        if ([DateTime]::UtcNow -ge $readyBy) { throw 'Launcher timed out before loopback landing.' }
        Start-Sleep -Milliseconds 200
    }

    $request = [Net.WebRequest]::Create("http://127.0.0.1:$apiPort/health")
    $request.Proxy = $null
    $request.Timeout = 3500
    $health = $request.GetResponse()
    try { if ([int] $health.StatusCode -ne 200) { throw 'Isolated backend did not reach health.' } }
    finally { $health.Dispose() }

    do { $secondWeb = Get-FreePort; $secondApi = Get-FreePort } until ($secondWeb -ne $secondApi)
    Assert-Refused (Start-Launcher $secondWeb $secondApi) '[ALREADY_RUNNING]'
    if (-not (Read-LocalLanding $webPort)) { throw 'Duplicate attempt affected the first instance.' }
    Write-Host 'Native local landing/health and duplicate-instance checks passed.'

    # Hard termination cannot run finally. The Windows job must still close ONLY
    # the child listeners and leave our unrelated listener running.
    $active.Process.Kill()
    if (-not $active.Process.WaitForExit(10000)) { throw 'Launcher did not stop.' }
    $closedBy = [DateTime]::UtcNow.AddSeconds(15)
    while ((Test-Listening $webPort) -or (Test-Listening $apiPort)) {
        if ([DateTime]::UtcNow -ge $closedBy) { throw 'Owned backend/gateway remained listening after parent termination.' }
        Start-Sleep -Milliseconds 200
    }
    if (-not (Test-Listening $preExistingPort)) { throw 'Unrelated listener was stopped.' }
    Write-Host 'Windows job closed owned listener processes on forced termination; unrelated listener remained.'
} finally {
    if ($foreign) { $foreign.Stop() }
    foreach ($process in $children) {
        try { if (-not $process.HasExited) { $process.Kill(); [void] $process.WaitForExit(10000) } }
        finally { $process.Dispose() }
    }
}
