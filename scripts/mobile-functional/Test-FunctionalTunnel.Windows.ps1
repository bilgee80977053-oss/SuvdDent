param([Parameter(Mandatory = $true)] [string] $PackageRoot)
$ErrorActionPreference = 'Stop'
$package = (Resolve-Path -LiteralPath $PackageRoot).Path
$launcher = Join-Path $package 'scripts\mobile-functional\Start-Mobile-Functional.ps1'
$powerShell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$start = [Diagnostics.ProcessStartInfo]::new()
$start.FileName = $powerShell
$data = Join-Path ([IO.Path]::GetTempPath()) ('SuvdDent Functional Tunnel QA ' + [guid]::NewGuid().ToString('N'))
$start.Arguments = "-NoProfile -NonInteractive -File `"$launcher`" -UseEnvironmentSmtp -DataDirectory `"$data`" -AllowedRecipient allowed-test-inbox@example.invalid"
$start.EnvironmentVariables['SUVD_MOBILE_GMAIL_USERNAME'] = 'suvddent-functional-ci@example.invalid'
$start.EnvironmentVariables['SUVD_MOBILE_GMAIL_APP_PASSWORD'] = 'abcdefghijklmnop'
[void] $start.EnvironmentVariables.Remove('SUVD_MOBILE_GMAIL_FROM')
$start.UseShellExecute = $false
$start.RedirectStandardOutput = $true
$start.RedirectStandardError = $true
$p = [Diagnostics.Process]::Start($start)
$stderr = $p.StandardError.ReadToEndAsync()
$lines = $p.StandardOutput
$read = $lines.ReadLineAsync()
$deadline = [DateTime]::UtcNow.AddSeconds(205)
$publicUrl = $png = $svg = $diagnostic = $null
try {
    do {
        if ($read.IsCompleted) {
            $line = $read.GetAwaiter().GetResult()
            if ($null -eq $line) { break }
            if ($line -cmatch '^SuvdDent Mobile Functional: (https://[a-z0-9][a-z0-9-]{1,62}\.trycloudflare\.com/)$') { $publicUrl = $Matches[1] }
            if ($line -cmatch '^QR \(PNG\): (.+\\SuvdDent_Mobile_TEMPORARY_QR\.png)$') { $png = $Matches[1] }
            if ($line -cmatch '^QR \(SVG\): (.+\\SuvdDent_Mobile_TEMPORARY_QR\.svg)$') { $svg = $Matches[1] }
            if ($line -cmatch '^\[(?:API_|GATEWAY_|TUNNEL_|VERIFY_)[A-Za-z0-9_]+\]') { $diagnostic = $Matches[0] }
            # Do not print launcher output (contains demo PIN, local file paths and short-lived URL).
            $read = $lines.ReadLineAsync()
        } else { Start-Sleep -Milliseconds 120 }
    } until (($publicUrl -and $png -and $svg) -or [DateTime]::UtcNow -ge $deadline)
    if (-not $publicUrl -or -not $png -or -not $svg -or $p.HasExited) {
        throw "Live Quick Tunnel/QR not verified. Safe diagnostic: $diagnostic"
    }
    $a = Get-Item -LiteralPath $png
    $b = Get-Item -LiteralPath $svg
    if ($a.Length -lt 150 -or $b.Length -lt 150) { throw 'QR output missing or too small.' }
    $signature = [BitConverter]::ToString(([IO.File]::ReadAllBytes($a.FullName))[0..7])
    if ($signature -cne '89-50-4E-47-0D-0A-1A-0A' -or -not [IO.File]::ReadAllText($b.FullName).StartsWith('<svg ')) {
        throw 'Invalid PNG/SVG format.'
    }
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $response = Invoke-WebRequest -UseBasicParsing -Uri $publicUrl -TimeoutSec 8 -MaximumRedirection 0
    if ($response.StatusCode -ne 200 -or -not $response.Content.Contains('name="pin"')) { throw 'External PIN landing failed.' }
    try {
        Invoke-WebRequest -UseBasicParsing -Uri ($publicUrl + '__mobile_demo/health') -TimeoutSec 8 -MaximumRedirection 0 | Out-Null
        throw 'Health unexpectedly disclosed without proof.'
    } catch {
        if (-not $_.Exception.Response -or [int] $_.Exception.Response.StatusCode -ne 404) { throw }
        $_.Exception.Response.Dispose()
    }
    Write-Host 'Windows PowerShell 5.1: real Quick Tunnel HTTPS, proof-gated health, PIN landing and temporary PNG/SVG passed.'
} finally {
    if (-not $p.HasExited) { $p.Kill(); [void] $p.WaitForExit(5000) }
    $p.Dispose()
    Remove-Item -LiteralPath $data -Recurse -Force -ErrorAction SilentlyContinue
}
