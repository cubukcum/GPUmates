[CmdletBinding()]
param(
    [Parameter(Mandatory)][System.Net.IPAddress]$CoordinatorIP,
    [Parameter(Mandatory)][ValidatePattern('^[A-Za-z0-9 ._-]{1,64}$')][string]$NodeName,
    [Parameter(Mandatory)][string]$InstallRoot,
    [ValidateRange(1024, 65535)][int]$RouterPort = 8080,
    [ValidateRange(1024, 65535)][int]$DashboardPort = 8090,
    [ValidateRange(1024, 65535)][int]$ControlPort = 8091,
    [switch]$RefreshIdentity
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$Principal = [Security.Principal.WindowsPrincipal]::new($Identity)
if (-not $Principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Coordinator installation must run with Administrator privileges.'
}
if ($CoordinatorIP.AddressFamily -ne [Net.Sockets.AddressFamily]::InterNetwork) {
    throw 'CoordinatorIP must be one IPv4 address.'
}
$CoordinatorAddress = $CoordinatorIP.IPAddressToString
$LocalIPv4 = @(
    [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() |
        Where-Object OperationalStatus -eq ([Net.NetworkInformation.OperationalStatus]::Up) |
        ForEach-Object { $_.GetIPProperties().UnicastAddresses } |
        Where-Object { $_.Address.AddressFamily -eq [Net.Sockets.AddressFamily]::InterNetwork } |
        ForEach-Object { $_.Address.IPAddressToString }
)
if ($CoordinatorAddress -notin $LocalIPv4) {
    throw "Coordinator IP $CoordinatorAddress is not assigned to this PC."
}

$ResolvedInstallRoot = (Resolve-Path -LiteralPath $InstallRoot -ErrorAction Stop).Path
Import-Module (Join-Path $PSScriptRoot 'GPUmates.Network.psm1') -Force
$SavedNetwork = Get-GPUmatesNetworkConfiguration -ProjectRoot $ResolvedInstallRoot
if (-not $PSBoundParameters.ContainsKey('RouterPort')) { $RouterPort = $SavedNetwork.routerPort }
if (-not $PSBoundParameters.ContainsKey('DashboardPort')) { $DashboardPort = $SavedNetwork.dashboardPort }
if (-not $PSBoundParameters.ContainsKey('ControlPort')) { $ControlPort = $SavedNetwork.controlPort }
if (@(@($RouterPort, $DashboardPort, $ControlPort) | Select-Object -Unique).Count -ne 3) {
    throw 'Router, dashboard, and Control Center ports must be different.'
}
$ConfigRoot = Join-Path $ResolvedInstallRoot 'config'
$NodeConfigPath = Join-Path $ConfigRoot 'telemetry-nodes.json'
$ModelPresetPath = Join-Path $ConfigRoot 'gpumates-models.ini'
New-Item -ItemType Directory -Path $ConfigRoot -Force | Out-Null
$Utf8NoBom = [Text.UTF8Encoding]::new($false)
$NetworkConfiguration = [pscustomobject][ordered]@{
    schemaVersion = 1
    routerPort = $RouterPort
    dashboardPort = $DashboardPort
    controlPort = $ControlPort
}
[IO.File]::WriteAllText(
    (Join-Path $ConfigRoot 'network.json'),
    (($NetworkConfiguration | ConvertTo-Json) + [Environment]::NewLine),
    $Utf8NoBom
)

$NodeConfiguration = [pscustomobject][ordered]@{
    schemaVersion = 1
    network       = $NetworkConfiguration
    dashboard     = [pscustomobject][ordered]@{
        allowedClientIps = @($CoordinatorAddress)
    }
    nodes         = @(
        [pscustomobject][ordered]@{
            name      = $NodeName.Trim()
            host      = '127.0.0.1'
            displayIp = $CoordinatorAddress
            local     = $true
            port      = 9835
            role      = 'coordinator'
        }
    )
    llama         = [pscustomobject][ordered]@{
        enabled = $true
        baseUrl = "http://127.0.0.1:$RouterPort"
    }
}
# Setup runs elevated. Let each Windows user apply an explicit identity
# change to their own profile on their next Control Center launch.
$Revision = $null
if ($PSBoundParameters['RefreshIdentity']) {
    $Revision = [Guid]::NewGuid().ToString('N')
}
elseif (Test-Path -LiteralPath $NodeConfigPath -PathType Leaf) {
    # An ordinary update can occur before every user has opened the new role.
    try {
        $Previous = Get-Content -LiteralPath $NodeConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($Previous.PSObject.Properties['identityRevision'] -and $Previous.identityRevision -match '^[0-9a-f]{32}$' -and
            $Previous.nodes[0].name -ceq $NodeName.Trim() -and $Previous.nodes[0].displayIp -eq $CoordinatorAddress) {
            $Revision = $Previous.identityRevision
        }
    }
    catch {
        Write-Warning 'Setup could not read the previous installation seed. The new seed will leave existing user profiles unchanged.'
    }
}
if ($Revision) {
    $NodeConfiguration | Add-Member -NotePropertyName identityRevision -NotePropertyValue $Revision
}
$NodeJson = $NodeConfiguration | ConvertTo-Json -Depth 12
[IO.File]::WriteAllText(
    $NodeConfigPath,
    $NodeJson + [Environment]::NewLine,
    $Utf8NoBom
)

# Ship a clean library. An upgrade must keep existing presets even if a drive
# holding their GGUF files is disconnected during installation.
if (-not (Test-Path -LiteralPath $ModelPresetPath -PathType Leaf)) {
    [IO.File]::WriteAllText($ModelPresetPath, 'version = 1' + [Environment]::NewLine, $Utf8NoBom)
}

Write-Host "GPUmates Coordinator seed configuration prepared for $($NodeName.Trim()) at $CoordinatorAddress."
Write-Host "Ports: chat/API $RouterPort, dashboard $DashboardPort, local Control Center $ControlPort."
