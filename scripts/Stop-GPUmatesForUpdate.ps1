[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$InstallRoot,
    [Parameter(Mandatory)][ValidateSet('coordinator','worker')][string]$InstalledRole,
    [string]$ErrorPath,
    [switch]$AllowInterruption
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Setup extracts this helper privately. Never run code from the old installation.
function Get-RegisteredUpdate {
    $Hive = [Microsoft.Win32.RegistryKey]::OpenBaseKey('LocalMachine', 'Registry64')
    try {
        $Key = $Hive.OpenSubKey('SOFTWARE\GPUmates\Unified')
        if ($null -eq $Key) { throw 'No unified installation.' }
        try {
            [pscustomobject]@{
                InstallRoot   = $Key.GetValue('InstallPath', $null, 'DoNotExpandEnvironmentNames')
                InstalledRole = $Key.GetValue('InstallRole', $null, 'DoNotExpandEnvironmentNames')
            }
        }
        finally { $Key.Dispose() }
    }
    finally { $Hive.Dispose() }
}

function Assert-UpdateRegistration {
    try {
        $Stored = Get-RegisteredUpdate
        $Marker = Join-Path $InstallRoot 'install-role.txt'
        if ($InstallRoot -match '^[a-z]:\\[^"]+$' -and [IO.Path]::GetFullPath($InstallRoot) -eq $InstallRoot -and
            $Stored.InstallRoot -eq $InstallRoot -and $Stored.InstalledRole -eq $InstalledRole -and
            [IO.File]::ReadAllText($Marker).Trim() -eq $InstalledRole) { return }
    }
    catch { }
    throw 'Setup cannot verify the existing GPUmates folder and role. Repair the installation before updating.'
}

function Get-UpdateTargets {
    $Executables = @{}
    if ($InstalledRole -eq 'coordinator') {
        $Executables['llama-server.exe'] = Join-Path $InstallRoot 'runtime\llama-server.exe'
        $Executables['GPUmates-Coordinator.exe'] = Join-Path $InstallRoot 'GPUmates-Coordinator.exe'
        $Scripts = @('Start-GPUmatesControlCenter','Start-GPUmatesDashboard','Start-ModelRouter',
            'Start-ModelRouterFromControl','Start-Coordinator','Apply-CoordinatorSharing')
    }
    else {
        $Executables['ggml-rpc-server.exe'] = Join-Path $InstallRoot 'runtime\ggml-rpc-server.exe'
        $Scripts = @('Start-WorkerStack','Start-WorkerFromConfig','Start-Worker','Start-TelemetryFromConfig',
            'Start-TelemetryAgent','Show-WorkerStatus','Set-WorkerCache','Clear-WorkerAgentKey')
    }

    # Only accept a direct -File launch. A command, log message or another
    # script's arguments can contain an identical file name and even "-File".
    $Hosts = @('powershell.exe','pwsh.exe')
    $ShellPaths = @(
        (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe')
        (Join-Path $env:SystemRoot 'SysWOW64\WindowsPowerShell\v1.0\powershell.exe')
        (Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe')
        (Get-Process -Id $PID).Path
    )
    $Options = '(?:-NoLogo|-NoProfile|-NonInteractive|-NoExit|-WindowStyle\s+(?:Normal|Hidden)|-ExecutionPolicy\s+Bypass)'
    $Launch = '^\s*(?:"[^"]+"|[^\s"]+)\s+(?:' + $Options + '\s+)*-File\s+(?:"(?<file>[^"]+)"|(?<file>[^\s"]+))(?<args>\s.*|$)'
    $Names = $Hosts + @($Executables.Keys)
    $Filter = ($Names | ForEach-Object { "Name = '$_'" }) -join ' OR '
    $Rows = @(Get-CimInstance Win32_Process -Filter $Filter -OperationTimeoutSec 8)
    foreach ($Row in $Rows) {
        $Port = 0
        $Name = $Row.Name
        if ($Name -in $Hosts) {
            if ($Row.ExecutablePath -notin $ShellPaths) { continue }
            if ([string]$Row.CommandLine -notmatch $Launch) { continue }
            $ScriptFile = $Matches.file
            $Arguments = $Matches.args
            $Name = [IO.Path]::GetFileNameWithoutExtension($ScriptFile)
            if ($Name -notin $Scripts -or $ScriptFile -ne (Join-Path $InstallRoot "scripts\$Name.ps1")) { continue }
            if ($Name -in 'Apply-CoordinatorSharing','Set-WorkerCache','Clear-WorkerAgentKey') {
                throw 'Finish the open GPUmates settings or key change before retrying Setup.'
            }
            if ($Name -eq 'Start-GPUmatesControlCenter') {
                # Use the running controller's port, even when Setup changes it.
                if ($Arguments -match '(?:^|\s)-Port\s+(\d+)(?=\s|$)') { $Port = [int]$Matches[1] }
                else {
                    $Listeners = @(Get-CimInstance -Namespace root/StandardCimv2 -ClassName MSFT_NetTCPConnection -OperationTimeoutSec 5 -Filter (
                        "State = 2 AND LocalAddress = '127.0.0.1' AND OwningProcess = $($Row.ProcessId)"))
                    if ($Listeners.Count -ne 1) { throw 'Wait for the Control Center to finish starting and retry Setup.' }
                    $Port = $Listeners[0].LocalPort
                }
            }
        }
        elseif ($Executables[$Name] -ne $Row.ExecutablePath) { continue }

        [pscustomobject]@{ Name = $Name; Port = $Port; Row = $Row; Process = $null }
    }
}

function Open-UpdateTarget {
    param($Target)
    $Row = $Target.Row
    $Process = [Diagnostics.Process]::GetProcessById([int]$Row.ProcessId)
    $Target.Process = $Process
    # Keep the handle open until all shutdown work is done. CIM timestamps
    # have microsecond precision, while process creation times use 100 ns.
    $null = $Process.Handle
    $Delta = $Process.StartTime.ToUniversalTime().Ticks - $Row.CreationDate.ToUniversalTime().Ticks
    if ([Math]::Abs($Delta) -ge 10 -or $Process.MainModule.FileName -ne $Row.ExecutablePath) {
        throw 'A GPUmates process changed during the update check. Retry Setup.'
    }
    $Owner = Invoke-CimMethod -InputObject $Row -MethodName GetOwnerSid -OperationTimeoutSec 5
    if ($Owner.ReturnValue -ne 0 -or $Owner.Sid -ne [Security.Principal.WindowsIdentity]::GetCurrent().User.Value -or
        $Process.SessionId -ne [Diagnostics.Process]::GetCurrentProcess().SessionId) {
        throw 'GPUmates is open in another Windows account or session. Close it there and retry Setup.'
    }
}

function Test-ConnectedRuntime {
    param([array]$Targets)
    $RuntimeIds = @($Targets | Where-Object { $_.Name -in 'llama-server.exe','ggml-rpc-server.exe' } |
        ForEach-Object { $_.Process.Id })
    if (-not $RuntimeIds.Count) { return $false }
    # TCP state 5 is Established. Include LAN and local clients, even when
    # the old installation uses different ports from those chosen in Setup.
    $Owners = ($RuntimeIds | ForEach-Object { "OwningProcess = $_" }) -join ' OR '
    $Connections = @(Get-CimInstance -Namespace root/StandardCimv2 -ClassName MSFT_NetTCPConnection -Filter "State = 5 AND ($Owners)" -OperationTimeoutSec 5)
    return $Connections.Count -gt 0
}

function Stop-UpdateTarget {
    param($Target)
    $Process = $Target.Process
    if ($Process.HasExited) { return }
    if ($Target.Name -eq 'Start-GPUmatesControlCenter') {
        . (Join-Path $PSScriptRoot 'Request-ControlCenterExit.ps1')
        if (-not (Request-ControlCenterExit -Process $Process -Port $Target.Port)) {
            throw 'The Control Center did not confirm shutdown. Finish any open dialogs or settings changes and retry Setup.'
        }
        return
    }
    # The native servers, worker shells and dashboard have no shutdown API.
    # Let wrappers return normally first when their native child exits.
    if ($Target.Name -in 'Start-ModelRouterFromControl','Start-ModelRouter','Start-WorkerFromConfig','Start-Worker') {
        if ($Process.WaitForExit(750)) { return }
    }
    if (-not $Process.HasExited) {
        try { $Process.Kill() }
        catch { if (-not $Process.HasExited) { throw } }
        if (-not $Process.WaitForExit(5000)) { throw "GPUmates could not stop $($Target.Name). Retry Setup." }
    }
}

function Invoke-UpdateShutdown {
    Assert-UpdateRegistration
    $Targets = @(Get-UpdateTargets)
    if (-not $Targets.Count) { return }
    try {
        # Verify every handle and check for connected clients before stopping
        # anything, including the Control Center and telemetry.
        foreach ($Target in $Targets) { Open-UpdateTarget $Target }
        if (-not $AllowInterruption -and (Test-ConnectedRuntime $Targets)) {
            $script:ResultCode = 2
            throw 'Active inference or worker connections detected. Let jobs finish before updating.'
        }
        Assert-UpdateRegistration
        $Order = @('Start-GPUmatesControlCenter','GPUmates-Coordinator.exe','Start-WorkerStack','Show-WorkerStatus',
            'llama-server.exe','ggml-rpc-server.exe')
        foreach ($Name in $Order) {
            foreach ($Target in $Targets) {
                if ($Target.Name -eq $Name) { Stop-UpdateTarget $Target }
            }
        }
        foreach ($Target in $Targets) {
            if ($Target.Name -notin $Order) { Stop-UpdateTarget $Target }
        }
        if (@(Get-UpdateTargets).Count) { throw 'GPUmates restarted while Setup was closing it. Retry Setup.' }
    }
    finally {
        foreach ($Target in $Targets) {
            if ($null -ne $Target.Process) { $Target.Process.Dispose() }
        }
    }
}

$script:ResultCode = 1
try { Invoke-UpdateShutdown }
catch {
    # Never return command lines, tokens or paths from failed system queries.
    $Message = if ($_.Exception -is [Management.Automation.RuntimeException] -and
        $_.Exception.WasThrownFromThrowStatement -and $_.TargetObject -is [string]) {
        [string]$_.TargetObject
    }
    else { 'Windows could not verify or stop GPUmates. Wait for startup or shutdown to finish and retry Setup as Administrator.' }
    if ($ErrorPath) { [IO.File]::WriteAllText($ErrorPath, $Message) }
    else { Write-Host $Message }
    exit $script:ResultCode
}
