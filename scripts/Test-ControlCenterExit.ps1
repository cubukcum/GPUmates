[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Request-ControlCenterExit.ps1')

# Give the fixture its own mutex, installation, user data and loopback port.
# The real Control Center can keep running throughout this test.
$Id = [Guid]::NewGuid().ToString('N')
$Parent = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$Base = [IO.Path]::GetFullPath((Join-Path $Parent "gpumates-exit-$Id"))
if ([IO.Path]::GetDirectoryName($Base) -ne $Parent.TrimEnd('\')) { throw 'Unexpected test location.' }
$Root = Join-Path $Base 'GPUmates'
$OldAppData = $env:LOCALAPPDATA
$Controller = $null
$Self = [Diagnostics.Process]::GetCurrentProcess()
$Probe = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
New-Item -ItemType Directory -Path $Root | Out-Null
try {
    & (Join-Path $PSScriptRoot '..\installer\unified\tests\New-UpdateFixture.ps1') -Base $Base
    [IO.File]::WriteAllText((Join-Path $Base 'registration.txt'), 'coordinator')
    [IO.File]::WriteAllText((Join-Path $Root 'install-role.txt'), 'coordinator')
    $env:LOCALAPPDATA = Join-Path $Base 'Profile'
    $SessionPath = Join-Path $env:LOCALAPPDATA 'GPUmates\Coordinator\control-session.dpapi'
    foreach ($Dir in 'scripts', 'config', 'coordinator\static') {
        New-Item -ItemType Directory -Path (Join-Path $Root $Dir) -Force | Out-Null
    }
    foreach ($Module in 'GPUmates.Network.psm1', 'GPUmates.Telemetry.psm1') {
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot $Module) -Destination (Join-Path $Root 'scripts')
    }
    $Name = 'Start-GPUmatesControlCenter.ps1'
    $ScriptPath = Join-Path $Root "scripts\$Name"
    $Source = [IO.File]::ReadAllText((Join-Path $PSScriptRoot $Name))
    $Marker = 'GPUmates-Coordinator-Control-'
    if (-not $Source.Contains($Marker)) { throw 'Cannot isolate the Control Center mutex.' }
    [IO.File]::WriteAllText($ScriptPath, $Source.Replace($Marker, "GPUmates-Test-$Id-"), [Text.Encoding]::UTF8)
    $Seed = @{
        schemaVersion = 1
        dashboard = @{ allowedClientIps = @('192.168.1.1') }
        nodes = @(@{ name = 'Exit fixture'; host = '127.0.0.1'; displayIp = '192.168.1.1'; role = 'coordinator'; port = 9835; local = $true })
    }
    $Seed | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $Root 'config\telemetry-nodes.json') -Encoding UTF8
    [IO.File]::WriteAllText((Join-Path $Root 'config\gpumates-models.ini'), 'version = 1')

    $Probe.Start()
    $Port = $Probe.LocalEndpoint.Port
    $Probe.Stop()
    $Arguments = '-NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "{0}" -Port {1} -SkipAutoStart' -f $ScriptPath, $Port
    $Shell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $Controller = Start-Process -FilePath $Shell -ArgumentList $Arguments -WindowStyle Hidden -PassThru -WorkingDirectory $Root
    $null = $Controller.Handle
    $Deadline = [DateTime]::UtcNow.AddSeconds(15)
    while (-not [IO.File]::Exists($SessionPath)) {
        if ($Controller.HasExited -or [DateTime]::UtcNow -gt $Deadline) { throw 'Test Control Center did not start.' }
        Start-Sleep -Milliseconds 80
    }
    if (Request-ControlCenterExit -Process $Self -Port $Port) { throw 'Accepted a different listener owner.' }
    $Session = [IO.File]::ReadAllLines($SessionPath)
    $Stale = $Session.Clone()
    $Stale[1] = [Guid]::NewGuid().ToString('D')
    [IO.File]::WriteAllLines($SessionPath, $Stale)
    if (Request-ControlCenterExit -Process $Controller -Port $Port) { throw 'Accepted a stale session.' }
    $Stale = $Session.Clone()
    $Stale[3] = 'invalid'
    [IO.File]::WriteAllLines($SessionPath, $Stale)
    if (Request-ControlCenterExit -Process $Controller -Port $Port) { throw 'Accepted an invalid token.' }
    if ($Controller.HasExited) { throw 'Stopped the controller without a verified session.' }
    Write-Host '[PASS] Unrelated listener, stale session and malformed token left the test controller running.'

    [IO.File]::WriteAllLines($SessionPath, $Session)
    # Simulate a busy controller without making the live fixture process stall.
    $Probe.Start()
    $Pending = $Probe.AcceptTcpClientAsync()
    $Timer = [Diagnostics.Stopwatch]::StartNew()
    if (Request-ControlCenterExit -Process $Self -Port $Probe.LocalEndpoint.Port) { throw 'Accepted a hung listener.' }
    if (-not $Pending.Wait(1000) -or $Timer.Elapsed.TotalSeconds -gt 12) { throw 'Busy listener timeout failed.' }
    $Peer = $Pending.Result
    try {
        $Peer.ReceiveTimeout = 2000
        $Request = [IO.StreamReader]::new($Peer.GetStream()).ReadToEnd()
        if ($Request -notmatch '^GET /health HTTP/1\.1' -or $Request -match 'Control-Token') {
            throw 'Busy listener should receive only an unauthenticated health request.'
        }
    }
    finally { $Peer.Dispose(); $Probe.Stop() }
    Write-Host '[PASS] Busy controller timed out without receiving the shutdown token.'

    # Run the complete installer helper in the shell used by Setup. The only
    # simulated boundary is the registry entry for this temporary installation.
    $Helper = Join-Path $Base 'Stop-GPUmatesForUpdate.ps1'
    & $Shell -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $Helper -InstallRoot $Root -InstalledRole coordinator
    if ($LASTEXITCODE -ne 0) { throw 'Authenticated shutdown failed.' }
    if (-not $Controller.HasExited -or $Controller.ExitCode -ne 0 -or [IO.File]::Exists($SessionPath)) {
        throw 'The controller did not exit cleanly and remove its session.'
    }
    if (-not (Request-ControlCenterExit -Process $Controller -Port $Port)) { throw 'Repeated shutdown failed.' }
    Write-Host '[PASS] Graceful shutdown on a custom port removed the fixture session. Repeating it was harmless.'
}
finally {
    $env:LOCALAPPDATA = $OldAppData
    $Probe.Stop()
    $Self.Dispose()
    if ($Controller) {
        if (-not $Controller.HasExited) {
            $Controller.Kill()
            [void]$Controller.WaitForExit(5000)
        }
        $Controller.Dispose()
    }
    Remove-Item -LiteralPath $Base -Recurse -Force
}
