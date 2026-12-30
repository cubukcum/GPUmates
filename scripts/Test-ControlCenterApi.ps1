[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Security
Add-Type -AssemblyName System.Net.Http

function Assert-Condition {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}

function Invoke-TestRequest {
    param(
        [Parameter(Mandatory)][ValidatePattern('^/[A-Za-z0-9._/-]*$')][string]$Path,
        [int]$Expected = 200,
        [switch]$Authenticated,
        [string]$Body,
        [switch]$OmitOrigin
    )
    if ($Controller.HasExited) { throw 'The test controller exited unexpectedly.' }
    $Method = if ($Body) { [Net.Http.HttpMethod]::Post } else { [Net.Http.HttpMethod]::Get }
    $Request = [Net.Http.HttpRequestMessage]::new($Method, $BaseUrl + $Path)
    $Response = $null
    try {
        if ($Authenticated) { $Request.Headers.Add('X-GPUmates-Control-Token', $Token) }
        if ($Body) {
            if (-not $OmitOrigin) { $Request.Headers.Add('Origin', $BaseUrl) }
            $Request.Headers.Add('X-GPUmates-Control', '1')
            $Request.Content = [Net.Http.StringContent]::new($Body, [Text.Encoding]::UTF8, 'application/json')
        }
        $Response = $Client.SendAsync($Request).GetAwaiter().GetResult()
        Assert-Condition ([int]$Response.StatusCode -eq $Expected) "$Path returned HTTP $([int]$Response.StatusCode), expected $Expected."
        $Text = $Response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
        if ($Token -and $Text.Contains($Token)) { throw "$Path exposed the test token." }
        return $Text
    }
    finally {
        if ($Response) { $Response.Dispose() }
        $Request.Dispose()
    }
}

$Parent = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$Root = [IO.Path]::GetFullPath((Join-Path $Parent ('gpumates-api-' + [Guid]::NewGuid().ToString('N'))))
if ([IO.Path]::GetDirectoryName($Root) -ne $Parent.TrimEnd('\')) { throw 'Unexpected test location.' }
$DataRoot = Join-Path $Root 'Data'
$ConfigRoot = Join-Path $DataRoot 'Config'
$SessionPath = Join-Path $DataRoot 'control-session.dpapi'
$ErrorLog = Join-Path $Root 'control.err'
$Token = $null
$Controller = $null
$Client = $null
New-Item -ItemType Directory -Path $Root | Out-Null
try {
    # Isolate all state, including the seed files. Never load repository LAN addresses.
    New-Item -ItemType Directory -Path $ConfigRoot -Force | Out-Null
    $Seed = @{
        schemaVersion = 1
        dashboard = @{ allowedClientIps = @('192.168.1.1') }
        nodes = @(@{ name = 'API fixture'; host = '127.0.0.1'; displayIp = '192.168.1.1'; role = 'coordinator'; port = 9835; local = $true })
    }
    $Seed | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $ConfigRoot 'telemetry-nodes.json') -Encoding UTF8
    [IO.File]::WriteAllText((Join-Path $ConfigRoot 'gpumates-models.ini'), 'version = 1')
    $Probe = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    try {
        $Probe.Start()
        $Port = $Probe.LocalEndpoint.Port
    }
    finally { $Probe.Stop() }
    $BaseUrl = "http://127.0.0.1:$Port"
    $ControllerPath = Join-Path $PSScriptRoot 'Start-GPUmatesControlCenter.ps1'
    $Arguments = '-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{0}" -Port {1} -DataRoot "{2}" -SkipAutoStart' -f $ControllerPath, $Port, $DataRoot
    $PowerShell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $Controller = Start-Process -FilePath $PowerShell -ArgumentList $Arguments -PassThru -WindowStyle Hidden `
        -RedirectStandardError $ErrorLog -RedirectStandardOutput (Join-Path $Root 'control.out')

    # Retain the native handle so Windows PowerShell can read the exit code.
    $null = $Controller.Handle
    $Deadline = [DateTime]::UtcNow.AddSeconds(15)
    while (-not [IO.File]::Exists($SessionPath)) {
        if ($Controller.HasExited) {
            if ($Controller.ExitCode -eq 0) { throw 'Another Control Center owns this user session. The test did not contact it.' }
            throw "Test controller startup failed: $([IO.File]::ReadAllText($ErrorLog))"
        }
        if ([DateTime]::UtcNow -gt $Deadline) { throw 'Timed out waiting for a fresh test session.' }
        Start-Sleep -Milliseconds 75
    }
    $Handler = [Net.Http.HttpClientHandler]::new()
    $Handler.AllowAutoRedirect = $false
    $Handler.UseProxy = $false
    $Client = [Net.Http.HttpClient]::new($Handler)
    $Client.Timeout = [TimeSpan]::FromSeconds(12)
    $Client.DefaultRequestHeaders.ExpectContinue = $false
    $Session = [IO.File]::ReadAllLines($SessionPath)
    $Health = Invoke-TestRequest -Path '/health' | ConvertFrom-Json
    Assert-Condition ($Health.status -eq 'ok' -and $Session[0] -ceq 'GPUmatesControlSessionV1' -and $Health.sessionId -ceq $Session[1]) 'Unexpected controller session.'

    # Follow the launcher protocol for this throwaway session only.
    $Scope = if ($Session[2] -ceq 'CurrentUser') { 'CurrentUser' } elseif ($Session[2] -ceq 'LocalMachineAcl') { 'LocalMachine' } else { throw 'Unknown DPAPI scope.' }
    $Hash = [Security.Cryptography.SHA256]::Create()
    try { $Entropy = $Hash.ComputeHash([Text.Encoding]::UTF8.GetBytes('GPUmates Coordinator browser session schema 1')) }
    finally { $Hash.Dispose() }
    $Bytes = [Security.Cryptography.ProtectedData]::Unprotect([Convert]::FromBase64String($Session[3]), $Entropy, $Scope)
    try { $Token = [Text.Encoding]::UTF8.GetString($Bytes) }
    finally { [Array]::Clear($Bytes, 0, $Bytes.Length) }
    $Index = Invoke-TestRequest -Path '/'
    Assert-Condition ($Index.Contains('id="root"') -and $Index.Contains('GPUmates')) 'Missing Control Center root.'
    $Assets = [regex]::Matches($Index, '(?:src|href)="\.?(/assets/[A-Za-z0-9._-]+\.(?:css|js))"')
    Assert-Condition ($Assets.Count -ge 2) 'The control bundle is missing assets.'
    foreach ($Asset in $Assets) {
        $AssetText = Invoke-TestRequest -Path $Asset.Groups[1].Value
        Assert-Condition ($AssetText.Length -gt 100) 'Empty control asset.'
    }
    Write-Host '[PASS] Health and session identity, static index and production assets.'

    Invoke-TestRequest -Path '/api/v1/status' -Expected 403 | Out-Null
    $SettingsBody = '{"settings":{"contextSize":4096},"selectedWorkerIps":[]}'
    Invoke-TestRequest -Path '/api/v1/settings/save' -Body $SettingsBody -Authenticated -OmitOrigin -Expected 403 | Out-Null
    $Initial = Invoke-TestRequest -Path '/api/v1/status' -Authenticated | ConvertFrom-Json
    Assert-Condition ($Initial.sessionId -ceq $Health.sessionId) 'Status must identify the same session as health.'
    Assert-Condition ($Initial.coordinator.name -eq 'API fixture' -and $Initial.settings.contextSize -eq 8192) 'Unexpected initial configuration.'
    Assert-Condition ($Initial.workers.Count -eq 0 -and $Initial.models.Count -eq 0 -and -not $Initial.setup.complete) 'Expected an empty installation without keys.'
    Assert-Condition ($Initial.urls.control -eq $BaseUrl -and -not $Initial.services.router.running -and -not $Initial.services.dashboard.running) 'Unexpected managed service state.'
    Write-Host '[PASS] Token and origin enforcement, authenticated fresh-install status.'

    Invoke-TestRequest -Path '/api/v1/settings/save' -Authenticated -Body '{"contextSize":1}' -Expected 400 | Out-Null
    $Saved = Invoke-TestRequest -Path '/api/v1/settings/save' -Authenticated -Body $SettingsBody | ConvertFrom-Json
    $Updated = Invoke-TestRequest -Path '/api/v1/status' -Authenticated | ConvertFrom-Json
    Assert-Condition ($Saved.ok -and $Updated.settings.contextSize -eq 4096 -and $null -eq $Updated.lastError) 'Saved settings missing from status.'
    $Shutdown = Invoke-TestRequest -Path '/api/v1/shutdown' -Authenticated -Body '{}' | ConvertFrom-Json
    Assert-Condition ($Shutdown.ok -and $Controller.WaitForExit(5000)) 'Test controller did not stop cleanly.'
    if ($Controller.ExitCode -ne 0) { throw "Unexpected exit code '$($Controller.ExitCode)': $([IO.File]::ReadAllText($ErrorLog))" }
    Assert-Condition (-not [IO.File]::Exists($SessionPath) -and -not [IO.File]::Exists((Join-Path $DataRoot 'secrets.dpapi.json'))) 'Test session was not cleared.'
    Write-Host '[PASS] Settings validation and round trip, authenticated shutdown and session cleanup.'
}
finally {
    $Token = $null
    if ($Client) { $Client.Dispose() }
    if ($Controller) {
        if (-not $Controller.HasExited) {
            $Controller.Kill()
            [void]$Controller.WaitForExit(5000)
        }
        $Controller.Dispose()
    }
    Remove-Item -LiteralPath $Root -Recurse -Force
}
