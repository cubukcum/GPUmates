Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-GPUmatesWorkerConfiguration {
    [CmdletBinding()]
    param([string]$ConfigPath)

    if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
        $ConfigPath = Join-Path $env:ProgramData 'GPUmates\Worker\worker.json'
    }
    if (-not (Test-Path -LiteralPath $ConfigPath -PathType Leaf)) {
        throw "No worker settings at $ConfigPath. Run GPUmates Setup and choose GPU Worker."
    }
    $Path = (Resolve-Path -LiteralPath $ConfigPath).Path
    # Cache settings written by older releases are UTF-8 without a BOM.
    $Config = Get-Content -LiteralPath $Path -Encoding UTF8 -Raw | ConvertFrom-Json
    if (($Config.schemaVersion -isnot [int] -and $Config.schemaVersion -isnot [long]) -or $Config.schemaVersion -ne 1) {
        throw 'Unsupported GPUmates worker configuration version.'
    }
    foreach ($Field in @('coordinatorIP', 'workerIP')) {
        $Value = $Config.$Field
        $Address = $null
        if ($Value -isnot [string] -or -not [Net.IPAddress]::TryParse($Value, [ref]$Address) -or
            $Address.IPAddressToString -cne $Value -or $Value -notmatch '^(10\.|172\.(1[6-9]|2[0-9]|3[01])\.|192\.168\.)') {
            throw "Invalid $Field in worker settings. Run Setup with a private IPv4 address."
        }
    }
    if ($Config.workerIP -eq $Config.coordinatorIP) {
        throw 'The worker and coordinator must use different addresses.'
    }
    foreach ($Field in @('rpcPort', 'telemetryPort')) {
        $Port = $Config.$Field
        if (($Port -isnot [int] -and $Port -isnot [long]) -or $Port -lt 1024 -or $Port -gt 65535) {
            throw "Invalid $Field in worker settings. Expected a port from 1024 to 65535."
        }
    }
    if ($Config.rpcPort -eq $Config.telemetryPort) {
        throw 'RPC and telemetry ports must be different.'
    }
    if ($Config.nodeName -isnot [string] -or [string]::IsNullOrWhiteSpace($Config.nodeName) -or
        $Config.nodeName -notmatch '\A[\p{L}\p{N} ._-]{1,64}\z') {
        throw 'Invalid nodeName in worker settings. Run Setup with a valid worker name.'
    }
    $Cache = $Config.PSObject.Properties['cacheEnabled']
    if ($null -ne $Cache -and $Cache.Value -isnot [bool]) {
        throw 'Invalid GPUmates worker configuration: cacheEnabled must be true or false.'
    }
    return [pscustomobject]@{
        path          = $Path
        nodeName      = $Config.nodeName.Trim()
        workerIP      = $Config.workerIP
        coordinatorIP = $Config.coordinatorIP
        rpcPort       = [int]$Config.rpcPort
        telemetryPort = [int]$Config.telemetryPort
        cacheEnabled  = $null -ne $Cache -and $Cache.Value
    }
}

function Get-GPUmatesWorkerListeners {
    param([string]$WorkerIP, [int[]]$Ports)

    # Fresh starts have no listeners. Avoid two expensive CIM lookups and
    # two netstat fallbacks when no process is bound to either endpoint.
    $Addresses = @($WorkerIP, '0.0.0.0', '::')
    try {
        $Endpoints = [Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners()
        $Active = @($Endpoints | Where-Object { $_.Port -in $Ports -and $_.Address.IPAddressToString -in $Addresses })
        if ($Active.Count -eq 0) { return }
        $Ports = $Active.Port
    }
    catch [Net.NetworkInformation.NetworkInformationException] {
        # Some Windows policies block the fast .NET check. Query both ports.
    }
    try {
        Get-NetTCPConnection -State Listen -LocalPort $Ports -ErrorAction Stop |
            Where-Object { $_.LocalAddress -in $Addresses }
    }
    catch {
        # CIM can be restricted. Match the zero remote endpoint instead of a
        # localized LISTENING label. IPv6 wildcards can also cover IPv4.
        $Rows = & (Join-Path $env:SystemRoot 'System32\netstat.exe') -ano 2>$null
        if ($LASTEXITCODE -ne 0) { throw 'Unable to check local TCP listeners.' }
        $Observed = $false
        foreach ($Row in $Rows) {
            if ($Row -match '^\s*TCP\s+([\d.]+|\[::\]):(\d+)\s+(?:0\.0\.0\.0|\[::\]):0\s+\S+\s+(\d+)\s*$') {
                $Observed = $true
                $Address = $Matches[1].Trim('[]')
                if ($Address -notin $Addresses -or [int]$Matches[2] -notin $Ports) { continue }
                [pscustomobject]@{
                    LocalAddress  = $Address
                    LocalPort     = [int]$Matches[2]
                    OwningProcess = [int]$Matches[3]
                }
            }
        }
        if (-not $Observed) { throw 'Windows did not return TCP listener information. Check local permissions and try again.' }
    }
}

function New-GPUmatesWorkerGuard {
    param([Parameter(Mandatory)][string]$WorkerIP, [Parameter(Mandatory)][int]$Port)

    # The first-run AgentKey prompt precedes the telemetry listener. A named
    # handle also covers this gap and is released if the window is closed.
    $Created = $false
    $Guard = [Threading.Mutex]::new($false, "Local\GPUmates.Worker.$WorkerIP.$Port", [ref]$Created)
    if ($Created) { return $Guard }
    $Guard.Dispose()
}

function Get-GPUmatesWorkerServiceState {
    param([object[]]$Listeners, [string]$WorkerIP, [int]$Port, [string]$ExpectedPath, [switch]$Telemetry)

    $Bindings = @($Listeners | Where-Object { $_.LocalPort -eq $Port -and $_.LocalAddress -in @($WorkerIP, '0.0.0.0', '::') })
    if ($Bindings.Count -eq 0) {
        $Guard = $null
        if ([Threading.Mutex]::TryOpenExisting("Local\GPUmates.Worker.$WorkerIP.$Port", [ref]$Guard)) {
            $Guard.Dispose()
            return 'STARTING'
        }
        return 'STOPPED'
    }
    if ($Bindings.Count -ne 1 -or $Bindings[0].LocalAddress -ne $WorkerIP) { return 'CONFLICT' }
    $OwnerId = [int]$Bindings[0].OwningProcess
    try {
        if ($Telemetry) {
            $Owner = Get-CimInstance Win32_Process -Filter "ProcessId = $OwnerId" -ErrorAction Stop
            $FileArgument = '(?:^|\s)-File\s+"?' + [regex]::Escape($ExpectedPath) + '"?(?:\s|$)'
            if ($Owner.Name -eq 'powershell.exe' -and $Owner.CommandLine -match $FileArgument) {
                return 'RUNNING'
            }
        }
        elseif ((Get-Process -Id $OwnerId -ErrorAction Stop).Path -eq $ExpectedPath) {
            return 'RUNNING'
        }
    }
    catch {
        # An inaccessible owner is never treated as one of our services.
    }
    return 'CONFLICT'
}

function Get-GPUmatesWorkerStatus {
    [CmdletBinding()]
    param([string]$ConfigPath)

    $Config = Get-GPUmatesWorkerConfiguration -ConfigPath $ConfigPath
    $LocalAddresses = @(
        [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() |
            Where-Object { $_.OperationalStatus -eq 'Up' } |
            ForEach-Object { $_.GetIPProperties().UnicastAddresses } |
            ForEach-Object { $_.Address.IPAddressToString }
    )
    $Root = Split-Path -Parent $PSScriptRoot
    $RpcExe = Join-Path $Root 'runtime\ggml-rpc-server.exe'
    $TelemetryLauncher = Join-Path $PSScriptRoot 'Start-TelemetryFromConfig.ps1'
    $Listeners = @(Get-GPUmatesWorkerListeners -WorkerIP $Config.workerIP -Ports @($Config.rpcPort, $Config.telemetryPort))
    return [pscustomobject]@{
        config    = $Config
        assigned  = $Config.workerIP -in $LocalAddresses
        rpc       = Get-GPUmatesWorkerServiceState $Listeners $Config.workerIP $Config.rpcPort $RpcExe
        telemetry = Get-GPUmatesWorkerServiceState $Listeners $Config.workerIP $Config.telemetryPort $TelemetryLauncher -Telemetry
    }
}

function Start-GPUmatesWorkerServices {
    [CmdletBinding()]
    param([string]$ConfigPath)

    $Status = Get-GPUmatesWorkerStatus -ConfigPath $ConfigPath
    $Config = $Status.config
    if (-not $Status.assigned) {
        throw "This PC no longer has $($Config.workerIP). Check your LAN or run GPUmates Setup again with the current address."
    }
    $Root = Split-Path -Parent $PSScriptRoot
    $PowerShellExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $Launchers = [ordered]@{
        RPC       = Join-Path $PSScriptRoot 'Start-WorkerFromConfig.ps1'
        Telemetry = Join-Path $PSScriptRoot 'Start-TelemetryFromConfig.ps1'
    }
    # Check both ports and launchers before starting either service.
    foreach ($Service in $Launchers.Keys) {
        if ($Status.$Service -eq 'CONFLICT') {
            $Port = $Config.($Service + 'Port')
            throw "Cannot verify the $Service listener at $($Config.workerIP):$Port. Close conflicting windows and try again."
        }
    }
    foreach ($File in @($Launchers.Values) + (Join-Path $Root 'runtime\ggml-rpc-server.exe')) {
        if (-not (Test-Path -LiteralPath $File -PathType Leaf)) { throw "Missing $File. Run GPUmates Setup again." }
    }
    foreach ($Service in $Launchers.Keys) {
        if ($Status.$Service -ne 'STOPPED') {
            Write-Host "$Service is already $($Status.$Service.ToLowerInvariant())."
            continue
        }
        $Arguments = '-NoLogo -NoProfile -ExecutionPolicy Bypass -NoExit -File "{0}" -ConfigPath "{1}"' -f $Launchers[$Service], $Config.path
        Start-Process -FilePath $PowerShellExe -ArgumentList $Arguments -WorkingDirectory $Root -WindowStyle Normal | Out-Null
        Write-Host "Opened the $Service window."
    }
    Write-Host 'Keep both windows open. When prompted, enter the main PC AgentKey in the telemetry window.'
}

Export-ModuleMember -Function Get-GPUmatesWorkerConfiguration, Get-GPUmatesWorkerStatus, New-GPUmatesWorkerGuard, Start-GPUmatesWorkerServices
