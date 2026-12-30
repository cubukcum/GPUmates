[CmdletBinding()]
param(
    [Parameter(Mandatory)][System.Net.IPAddress]$CoordinatorIP,
    [Parameter(Mandatory)][ValidatePattern('^[A-Za-z0-9 ._-]{1,64}$')][string]$NodeName,
    [Parameter(Mandatory)][string]$InstallRoot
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
$ConfigRoot = Join-Path $ResolvedInstallRoot 'config'
$NodeConfigPath = Join-Path $ConfigRoot 'telemetry-nodes.json'
$ModelPresetPath = Join-Path $ConfigRoot 'gpumates-models.ini'
New-Item -ItemType Directory -Path $ConfigRoot -Force | Out-Null
$Utf8NoBom = [Text.UTF8Encoding]::new($false)

$NodeConfiguration = [pscustomobject][ordered]@{
    schemaVersion = 1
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
        baseUrl = 'http://127.0.0.1:8080'
    }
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
