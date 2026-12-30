[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'GPUmates.Worker.psm1') -Force

function Assert-WorkerTest {
    param([bool]$Passed, [string]$Failure)
    if (-not $Passed) { throw $Failure }
}

$File = [IO.Path]::GetTempFileName()
$LocalData = $env:LOCALAPPDATA
try {
    # No registry writes, installed configuration, cache, keys or hardware.
    $env:LOCALAPPDATA = Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString('N'))
    $Base = @{
        schemaVersion = 1
        nodeName = 'GPU PC 2'
        coordinatorIP = '192.168.50.10'
        workerIP = '192.168.50.20'
        rpcPort = 50052
        telemetryPort = 9835
    }
    foreach ($Invalid in @(
        @{ schemaVersion = 2 }, @{ schemaVersion = $true }, @{ workerIP = '0.0.0.0' }, @{ workerIP = '192.168.50.010' },
        @{ workerIP = '192.168.50.10' }, @{ coordinatorIP = '8.8.8.8' }, @{ coordinatorIP = '172.32.1.2' },
        @{ telemetryPort = 50052 }, @{ telemetryPort = 12 }, @{ rpcPort = 1234.1 },
        @{ rpcPort = 65536 }, @{ nodeName = ' ' }, @{ cacheEnabled = 'false' }
    )) {
        $Config = $Base.Clone()
        foreach ($Name in $Invalid.Keys) { $Config[$Name] = $Invalid[$Name] }
        [IO.File]::WriteAllText($File, ($Config | ConvertTo-Json))
        $Rejected = $false
        try { Get-GPUmatesWorkerConfiguration -ConfigPath $File | Out-Null }
        catch { $Rejected = $true }
        Assert-WorkerTest $Rejected "Invalid configuration accepted: $($Invalid | ConvertTo-Json -Compress)"
    }
    $Base.nodeName = 'GPU ' + [char]0x130 + '2'
    [IO.File]::WriteAllText($File, ($Base | ConvertTo-Json))
    $Config = Get-GPUmatesWorkerConfiguration -ConfigPath $File
    Assert-WorkerTest (-not $Config.cacheEnabled) 'Legacy workers must default to caching disabled.'
    foreach ($Action in @('Enable', 'Disable')) {
        & (Join-Path $PSScriptRoot 'Set-WorkerCache.ps1') -ConfigPath $File -Action $Action
        $Config = Get-GPUmatesWorkerConfiguration -ConfigPath $File
        Assert-WorkerTest ($Config.cacheEnabled -eq ($Action -eq 'Enable')) 'Cache preference failed to update.'
        Assert-WorkerTest ($Config.nodeName -ceq $Base.nodeName) 'Non-ASCII worker name changed on save.'
    }
    Write-Host '[PASS] Validated worker settings, legacy cache defaults and UTF-8 round trips.'

    & (Get-Module GPUmates.Worker) {
        $IP = '192.168.50.20'
        $Port = Get-Random -Minimum 40000 -Maximum 60000
        $Exe = 'C:\Program Files\GPUmates\Worker\runtime\ggml-rpc-server.exe'
        $Launcher = 'C:\Program Files\GPUmates\Worker\scripts\Start-TelemetryFromConfig.ps1'
        $Binding = [pscustomobject]@{ LocalAddress = $IP; LocalPort = $Port; OwningProcess = 123 }
        function Get-Process { [pscustomobject]@{ Path = $Exe } }
        function Get-CimInstance { [pscustomobject]@{ Name = 'powershell.exe'; CommandLine = $Command } }
        $Command = 'powershell.exe -NoProfile -File "' + $Launcher + '" -ConfigPath "C:\Test Config.json"'
        if ((Get-GPUmatesWorkerServiceState @($Binding) $IP $Port $Exe) -ne 'RUNNING') { throw 'RPC owner check failed.' }
        if ((Get-GPUmatesWorkerServiceState @($Binding) $IP $Port $Launcher -Telemetry) -ne 'RUNNING') { throw 'Telemetry owner check failed.' }
        $Command = 'powershell.exe -File "' + $Launcher + '.old"'
        if ((Get-GPUmatesWorkerServiceState @($Binding) $IP $Port $Launcher -Telemetry) -ne 'CONFLICT') { throw 'Wrong launcher accepted.' }
        $Binding.LocalAddress = '0.0.0.0'
        if ((Get-GPUmatesWorkerServiceState @($Binding) $IP $Port $Exe) -ne 'CONFLICT') { throw 'Wildcard listener accepted.' }
        $Binding.LocalAddress = '192.168.50.21'
        if ((Get-GPUmatesWorkerServiceState @($Binding) $IP $Port $Exe) -ne 'STOPPED') { throw 'Unrelated adapter matched.' }
        $Guard = New-GPUmatesWorkerGuard $IP $Port
        try {
            if ((Get-GPUmatesWorkerServiceState @() $IP $Port $Launcher -Telemetry) -ne 'STARTING') { throw 'Pending key prompt missed.' }
            if ($null -ne (New-GPUmatesWorkerGuard $IP $Port)) { throw 'Duplicate launcher allowed.' }
        }
        finally { $Guard.Dispose() }
        if ((Get-GPUmatesWorkerServiceState @() $IP $Port $Launcher -Telemetry) -ne 'STOPPED') { throw 'Guard leaked.' }
    }
    Write-Host '[PASS] Address-specific listeners, owner checks, conflicts and duplicate startup protection.'

    & (Get-Module GPUmates.Worker) {
        # Stub every launch and filesystem check, including presence of the
        # untracked runtime on clean source checkouts.
        $State = [pscustomobject]@{
            config = [pscustomobject]@{
                path = 'C:\Test Config.json'; workerIP = '192.168.50.20'; rpcPort = 50052; telemetryPort = 9835
            }
            assigned = $true; rpc = 'STOPPED'; telemetry = 'CONFLICT'
        }
        $Calls = [Collections.Generic.List[string]]::new()
        function Start-Process { param($FilePath, $ArgumentList, $WorkingDirectory, $WindowStyle) $Calls.Add($ArgumentList) }
        function Test-Path { return $true }
        function Get-GPUmatesWorkerStatus { return $State }
        $Refused = $false
        try { Start-GPUmatesWorkerServices }
        catch { $Refused = $_.Exception.Message -match 'Telemetry listener' }
        if (-not $Refused -or $Calls.Count -gt 0) { throw 'Conflict should prevent partial startup.' }
        $State.telemetry = 'STARTING'
        Start-GPUmatesWorkerServices
        if ($Calls.Count -ne 1 -or $Calls[0] -notmatch 'Start-WorkerFromConfig\.ps1') { throw 'Expected only RPC startup.' }
        $State.rpc = 'RUNNING'
        $State.telemetry = 'STOPPED'
        Start-GPUmatesWorkerServices
        if ($Calls.Count -ne 2 -or $Calls[1] -notmatch 'Start-TelemetryFromConfig\.ps1') { throw 'Expected only telemetry startup.' }
        $State.telemetry = 'RUNNING'
        Start-GPUmatesWorkerServices
        if ($Calls.Count -ne 2) { throw 'Duplicate windows would start.' }
    }
    Write-Host '[PASS] Startup refuses conflicting ports and only opens missing services.'
}
finally {
    $env:LOCALAPPDATA = $LocalData
    Remove-Item -LiteralPath $File -Force
}
