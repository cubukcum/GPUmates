[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Net.Http
Import-Module (Join-Path $PSScriptRoot 'GPUmates.Telemetry.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'GPUmates.Network.psm1') -Force

# Exercise the production functions without starting a controller or using an
# installed profile. Only a temporary directory and loopback sockets are used.
$Source = Join-Path $PSScriptRoot 'Start-GPUmatesControlCenter.ps1'
$Tokens = $null
$Errors = $null
$Ast = [Management.Automation.Language.Parser]::ParseFile($Source, [ref]$Tokens, [ref]$Errors)
if ($Errors.Count) { throw ($Errors | Out-String) }
foreach ($Statement in $Ast.EndBlock.Statements) {
    if ($Statement -is [Management.Automation.Language.FunctionDefinitionAst]) {
        . ([scriptblock]::Create($Statement.Extent.Text))
    }
}
function Assert-Condition {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}
function Assert-Rejected {
    param([scriptblock]$Action, [string]$Expected)
    try { & $Action }
    catch {
        if ($_.Exception.Message -like $Expected) { return }
        throw
    }
    throw "Expected rejection: $Expected"
}

$script:DashboardPoll = @{}
$script:ManagedProcessIds = @{ dashboard = @{ id = $PID; startTimeUtcTicks = 42 } }
$Listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
$Peer = $null
try {
    $Listener.Start()
    try {
        $null = [Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners()
    }
    catch {
        # Restricted test runners may deny the system-wide listener table.
        # Still require the exact endpoint of our own ephemeral test listener.
        function Test-DashboardListener {
            param([Net.IPEndPoint]$Endpoint)
            return $Endpoint.Equals($Listener.LocalEndpoint)
        }
        Write-Host '[INFO] System listener enumeration unavailable. Using the loopback fixture for endpoint verification.'
    }
    $Probe = Start-WorkerProbe -HostAddress '127.0.0.1' -PortNumber $Listener.LocalEndpoint.Port
    try {
        Assert-Condition ($Probe.task.Wait(2000) -and $Probe.client.Connected) 'Loopback probe failed.'
    }
    finally {
        $Probe.client.Dispose()
        $Listener.AcceptTcpClient().Dispose()
    }

    $PollArgs = @{
        IPAddress = '127.0.0.1'
        DashboardKey = 'test-dashboard-value'
        PortNumber = $Listener.LocalEndpoint.Port
        DashboardState = [pscustomobject]@{ running = $true; trackedDashboard = $true }
    }
    $InitialSample = Get-DashboardReadings @PollArgs
    Assert-Condition ($InitialSample.Count -eq 0) 'The first poll should return before the response.'
    $Accept = $Listener.AcceptTcpClientAsync()
    Assert-Condition ($Accept.Wait(3000)) 'The controller never polled its local dashboard.'
    $Peer = $Accept.Result
    $Peer.ReceiveTimeout = 3000
    $Request = Read-ControlHttpRequest -Stream $Peer.GetStream()
    Assert-Condition ($Request.path -eq '/api/v1/cluster' -and $Request.headers['x-gpumates-key'] -eq $PollArgs.DashboardKey) 'Expected an authenticated cluster request.'
    $Cluster = [pscustomobject]@{
        schemaVersion = 1; timestamp = [DateTimeOffset]::UtcNow.ToString('o')
        nodes = @(
            @{ node = @{ ip = '192.168.1.2' }; online = $true; gpu = @(@{ name = 'GPU'; memoryTotalMiB = 16384; memoryUsedMiB = 1024; uuid = 'hidden' }) },
            @{ node = @{ ip = '192.168.1.3' }; online = $false; error = 'unauthorized' }
        )
    }
    Write-ControlJson -Stream $Peer.GetStream() -StatusCode 200 -ReasonPhrase 'OK' -Value $Cluster
    Assert-Condition ($script:DashboardPoll.pending.Wait(2000)) 'Dashboard response timed out.'
    $Sample = Get-DashboardReadings @PollArgs
    Assert-Condition ($Sample['192.168.1.2'].gpu.Count -eq 1 -and $Sample['192.168.1.2'].gpu[0].memoryTotalMiB -eq 16384) 'Missing GPU details.'
    Assert-Condition ($Sample['192.168.1.3'].error -eq 'unauthorized') 'Expected a key mismatch diagnostic.'
    Assert-Condition (($Sample | ConvertTo-Json -Depth 8) -notmatch 'hidden|test-dashboard-value') 'Only display fields may be returned.'
    $Cluster.timestamp = [DateTimeOffset]::UtcNow.AddSeconds(-20).ToString('o')
    Assert-Condition ((ConvertTo-DeviceReadings -Cluster $Cluster).Count -eq 0) 'Stale samples must be discarded.'
    $PollArgs.DashboardState.trackedDashboard = $false
    Assert-Condition ((Get-DashboardReadings @PollArgs).Count -eq 0 -and $script:DashboardPoll.Count -eq 0) 'Unknown listeners must not be polled.'
    Write-Host '[PASS] Asynchronous loopback dashboard poll, GPU details, stale data, and listener changes.'
}
finally {
    if ($Peer) { $Peer.Dispose() }
    $Listener.Stop()
    Reset-DashboardPoll
}

# Simulate dropped packets deterministically rather than contact a LAN.
$script:Mode = 'timeout'
function Start-WorkerProbe {
    param($HostAddress, $PortNumber)
    $Client = [IO.MemoryStream]::new()
    $Client | Add-Member -NotePropertyName Connected -NotePropertyValue $true
    $TaskSource = [Threading.Tasks.TaskCompletionSource[bool]]::new()
    if ($script:Mode -eq 'mixed') {
        if (($HostAddress -eq '192.168.1.2') -eq ($PortNumber -eq 50052)) {
            $TaskSource.SetResult($true)
        }
        else {
            $TaskSource.SetException([Exception]::new('Connection refused.'))
        }
    }
    return [pscustomobject]@{ client = $Client; task = $TaskSource.Task }
}
$Fixtures = @(2..6 | ForEach-Object { [pscustomobject]@{ ip = "192.168.1.$_"; port = 9835 } })
$Watch = [Diagnostics.Stopwatch]::StartNew()
$Results = Get-WorkerReachability -Workers $Fixtures
$Watch.Stop()
Assert-Condition ($Results.Count -eq 10 -and $true -notin $Results.Values) 'Dropped packets should show both endpoints offline.'
Assert-Condition ($Watch.ElapsedMilliseconds -lt 2000) 'Offline workers must share one timeout.'
Write-Host "[PASS] Five simulated offline PCs, ten endpoints in $($Watch.ElapsedMilliseconds) ms."

$script:Mode = 'mixed'
$script:RouterRunning = $false
$script:ServiceChecks = 0
$script:LastError = $null
$Port = 8091
function Get-ManagedServiceState {
    param($Service)
    $script:ServiceChecks++
    return [pscustomobject]@{ running = ($Service -eq 'router' -and $script:RouterRunning); conflict = $false; error = $null }
}
function Start-HiddenPowerShellScript {
    $script:RouterRunning = $true
    return [pscustomobject]@{ process = [pscustomobject]@{ HasExited = $false } }
}
function Stop-ManagedService { throw 'Unexpected service stop.' }
function Invoke-RouterRequest { return [pscustomobject]@{ data = @() } }
function Invoke-ElevatedSharingHelper {
    param(
        [bool]$LanChatEnabled,
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$ChatClientIps,
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$DashboardClientIps
    )
    return 'Simulated firewall change.'
}

$Parent = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$TestRoot = [IO.Path]::GetFullPath((Join-Path $Parent ('gpumates-devices-' + [Guid]::NewGuid().ToString('N'))))
if ([IO.Path]::GetDirectoryName($TestRoot) -ne $Parent.TrimEnd('\')) { throw 'Unexpected test location.' }
New-Item -ItemType Directory -Path $TestRoot | Out-Null
try {
    $script:ProjectRoot = $TestRoot
    $script:NetworkConfiguration = Get-GPUmatesNetworkConfiguration -ProjectRoot $TestRoot
    $script:NodeConfigPath = Join-Path $TestRoot 'nodes.json'
    $script:ControlConfigPath = Join-Path $TestRoot 'control.json'
    $script:RouterRuntimeConfigPath = Join-Path $TestRoot 'router-runtime.json'
    $script:ModelPresetPath = Join-Path $TestRoot 'models.ini'
    $script:SecretsPath = Join-Path $TestRoot 'secrets.json'
    $CoordinatorName = 'PC ' + [char]0x00DC
    $NodeConfig = @{
        schemaVersion = 1
        nodes = @(@{ name = $CoordinatorName; role = 'coordinator'; host = '127.0.0.1'; port = 9835; displayIp = '192.168.1.1'; local = $true })
        dashboard = @{ allowedClientIps = @('192.168.1.1') }
    }
    [IO.File]::WriteAllText($script:NodeConfigPath, ($NodeConfig | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
    [IO.File]::WriteAllText($script:ModelPresetPath, 'version = 1')
    Save-ControlConfiguration -Configuration (Get-ControlConfiguration)
    Assert-Rejected { Start-RouterService } '*Add a GGUF model*'
    Assert-Condition (-not (Wait-ManagedServiceState -Service router -Running $true -LaunchProcess ([pscustomobject]@{ HasExited = $true }))) 'An exited launcher must fail immediately.'
    Set-WorkerNode -Action add -Name 'PC 2' -IPAddress 192.168.1.2 | Out-Null
    Set-WorkerNode -Action add -Name 'PC 3' -IPAddress 192.168.1.3 | Out-Null
    $script:ServiceChecks = 0
    $Status = Get-ControlStatus | ConvertTo-Json -Depth 10 | ConvertFrom-Json
    Assert-Condition ($Status.coordinator.name -eq $CoordinatorName) 'BOM-free UTF-8 config was misread.'
    Assert-Condition ($script:ServiceChecks -eq 2) 'Status must check each service exactly once.'
    Assert-Condition ($Status.workers.Count -eq 2 -and $Status.workers[0].selected -and $Status.workers[1].selected) 'New devices must be selected.'
    Assert-Condition ($Status.workers[0].rpcOnline -and -not $Status.workers[0].telemetryOnline) 'Incorrect compute-only status.'
    Assert-Condition (-not $Status.workers[1].rpcOnline -and $Status.workers[1].telemetryOnline) 'Incorrect telemetry-only status.'
    Assert-Condition ($Status.sharing.dashboardClientIps.Count -eq 0 -and $Status.sharing.chatClientIps.Count -eq 0) 'Registration changed sharing permissions.'
    $WithGpu = @(Get-WorkerStatus -Readings $Sample) | ConvertTo-Json -Depth 8 | ConvertFrom-Json
    Assert-Condition ($WithGpu[0].gpu -is [array] -and $WithGpu[1].telemetryError -eq 'unauthorized') 'GPU or telemetry error not mapped to a device.'
    Assert-Rejected { Set-WorkerNode -Action add -Name 'pc 2' -IPAddress 192.168.1.5 } '*already uses*'
    Assert-Rejected { Set-WorkerNode -Action add -Name 'PC F' -IPAddress 192.168.1.2 } '*already registered*'
    Assert-Rejected { Set-WorkerNode -Action update -OriginalIP 192.168.1.2 -Name 'PC 2' -IPAddress 192.168.1.3 } '*already registered*'
    Assert-Rejected { Set-WorkerNode -Action update -OriginalIP 192.168.1.5 -Name 'PC 5' -IPAddress 192.168.1.6 } '*Expected one worker*'
    Assert-Rejected { Set-WorkerNode -Action add -Name 'PC X' -IPAddress 192.168.1.1 } '*own worker*'
    foreach ($IP in @('127.0.0.1', '8.8.8.8', '10.1', '10.0.0.011', '192.168.1.0/24')) {
        Assert-Rejected { Set-WorkerNode -Action add -Name 'PC X' -IPAddress $IP } '*exact private IPv4*'
    }
    Write-Host '[PASS] UTF-8 configuration, independent RPC and telemetry, input validation, and duplicate handling.'

    $Config = Read-NodeConfiguration
    $Config.nodes[1].port = 9837
    Write-JsonAtomic -Path $script:NodeConfigPath -Value $Config
    Apply-SharingConfiguration -Enabled $false -ChatClientIps @() -DashboardClientIps @('192.168.1.2') | Out-Null
    Save-ControlSettings -Body ([pscustomobject]@{ selectedWorkerIps = @('192.168.1.2') })
    # Windows permits reads here but denies replacement. The first write to
    # control.json must be rolled back when the second file cannot be swapped.
    $Lock = [IO.File]::Open($script:NodeConfigPath, 'Open', 'Read', 'Read')
    try {
        Assert-Rejected { Set-WorkerNode -Action update -OriginalIP 192.168.1.2 -Name 'New' -IPAddress 192.168.1.4 } '*Replace*'
    }
    finally { $Lock.Dispose() }
    Assert-Condition ((Get-ControlConfiguration).selectedWorkerIps[0] -eq '192.168.1.2') 'Failed update lost a worker selection.'
    $Message = Set-WorkerNode -Action update -OriginalIP 192.168.1.2 -Name 'PC Two' -IPAddress 192.168.1.4
    $Status = Get-ControlStatus
    Assert-Condition ($Status.workers[0].name -eq 'PC Two' -and $Status.workers[0].selected -and $Status.workers[0].telemetryPort -eq 9837) 'Edit lost selection, name, or port.'
    Assert-Condition ($Status.sharing.dashboardClientIps[0] -eq '192.168.1.2' -and $Message -like '*remains in Sharing*') 'Address changes must preserve and flag earlier sharing choices.'
    Set-WorkerNode -Action update -OriginalIP 192.168.1.3 -Name 'PC Three' -IPAddress 192.168.1.3 | Out-Null
    Assert-Condition (-not (Get-ControlStatus).workers[1].selected) 'Renaming selected a disabled worker.'
    Set-WorkerNode -Action remove -IPAddress 192.168.1.4 | Out-Null
    Set-WorkerNode -Action remove -IPAddress 192.168.1.3 | Out-Null
    Assert-Condition ((Get-ControlStatus).workers.Count -eq 0 -and (Get-ControlConfiguration).selectedWorkerIps.Count -eq 0) 'Last worker could not be removed.'
    Write-Host '[PASS] Updating an IP, renaming, preserving custom ports and client access, removing last worker.'

    Set-WorkerNode -Action add -Name 'PC 3' -IPAddress 192.168.1.3 | Out-Null
    Save-ControlSettings -Body ([pscustomobject]@{ selectedWorkerIps = @() })
    [IO.File]::WriteAllText($script:ModelPresetPath, "version = 1`r`n[test]`r`nmodel = $TestRoot/test.gguf`r`n")
    Assert-Rejected { Start-RouterService } '*No registered GGUF file*'
    [IO.File]::WriteAllText((Join-Path $TestRoot 'test.gguf'), 'GGUF')
    Assert-Rejected { Start-RouterService -WorkerIps @('192.168.1.3') -WorkerSelectionSupplied } '*RPC is offline*'
    Assert-Condition ((Get-ControlConfiguration).selectedWorkerIps.Count -eq 0) 'Failed startup changed saved selection.'
    Start-RouterService -WorkerIps @() -WorkerSelectionSupplied
    Save-ControlSettings -Body ([pscustomobject]@{ selectedWorkerIps = @('192.168.1.3') })
    $Status = Get-ControlStatus | ConvertTo-Json -Depth 10 | ConvertFrom-Json
    Assert-Condition ($Status.services.router.workerIps -is [array] -and $Status.services.router.workerIps.Count -eq 0 -and $Status.workers[0].selected) 'Running selection confused with next start.'
    Write-JsonAtomic -Path $script:RouterRuntimeConfigPath -Value @{ schemaVersion = 1; workerIps = @('192.168.1.2') }
    $Active = (Get-ControlStatus).services.router.workerIps
    Assert-Condition ($Active -is [array] -and $Active.Count -eq 1 -and $Active[0] -eq '192.168.1.2') 'A single active worker must stay an array.'
    Apply-SharingConfiguration -Enabled $false -ChatClientIps @() -DashboardClientIps @() | Out-Null
    Assert-Condition ((Read-NodeConfiguration).dashboard.allowedClientIps.Count -eq 1 -and (Get-ControlStatus).sharing.dashboardClientIps.Count -eq 0) 'Could not clear both client lists while keeping the router running.'
    Write-Host '[PASS] Empty library and offline startup, coordinator-only mode, active versus saved workers, clearing sharing lists.'
}
finally {
    Remove-Item -LiteralPath $TestRoot -Recurse -Force
}
