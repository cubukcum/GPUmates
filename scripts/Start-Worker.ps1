[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [System.Net.IPAddress]$WorkerIP,
    [Parameter(Mandatory)]
    [System.Net.IPAddress]$CoordinatorIP,
    [ValidateRange(1024, 65535)]
    [int]$Port = 50052,
    [switch]$EnableCache,
    [switch]$DisableCache
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

foreach ($IP in @($WorkerIP, $CoordinatorIP)) {
    if ($IP.AddressFamily -ne [Net.Sockets.AddressFamily]::InterNetwork -or
        $IP.IPAddressToString -notmatch '^(10\.|172\.(1[6-9]|2[0-9]|3[01])\.|192\.168\.)') {
        throw 'WorkerIP and CoordinatorIP must be private IPv4 addresses.'
    }
}
if ($WorkerIP.Equals($CoordinatorIP)) { throw 'WorkerIP and CoordinatorIP must be different.' }

$ProjectRoot = Split-Path -Parent $PSScriptRoot
$RpcExe = (Resolve-Path -LiteralPath (Join-Path $ProjectRoot 'runtime\ggml-rpc-server.exe')).Path
$WorkerAddress = $WorkerIP.IPAddressToString
& (Join-Path $PSScriptRoot 'Test-RuntimeIntegrity.ps1') -Role Worker

if ($EnableCache -and $DisableCache) {
    throw 'Use either EnableCache or DisableCache, not both.'
}

$LocalIPv4 = [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() |
    Where-Object { $_.OperationalStatus -eq [System.Net.NetworkInformation.OperationalStatus]::Up } |
    ForEach-Object { $_.GetIPProperties().UnicastAddresses } |
    Where-Object { $_.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork } |
    ForEach-Object { $_.Address.IPAddressToString }

if ($WorkerAddress -notin $LocalIPv4) {
    throw "$WorkerAddress is not assigned to an active local interface. Run Get-NetworkInfo.ps1 and use PC2's wired IPv4 address."
}

$RpcArguments = @('-H', $WorkerAddress, '-p', $Port, '-d', 'CUDA0')
$PreviousLlamaCache = $env:LLAMA_CACHE
if ($EnableCache) {
    if ([string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) {
        throw 'LOCALAPPDATA is unavailable; the GPUmates tensor cache location cannot be resolved.'
    }
    # Keep GPUmates cache files separate from other llama.cpp installations and
    # namespace them by the pinned runtime build so upgrades cannot reuse an
    # incompatible tensor-cache format accidentally.
    $env:LLAMA_CACHE = Join-Path $env:LOCALAPPDATA 'GPUmates\Worker\TensorCache\b13810'
    $RpcArguments += '-c'
}

Write-Host "Starting llama.cpp RPC worker on $WorkerAddress`:$Port"
Write-Host "Only $CoordinatorIP may connect. RPC is unencrypted. Keep it on a trusted private LAN."
if ($EnableCache) {
    Write-Host 'Local RPC tensor caching is ENABLED. Cached data may remain on this PC.'
    Write-Host "Cache location: $env:LLAMA_CACHE\rpc"
}
else {
    Write-Host 'Local RPC tensor caching is disabled.'
}
Write-Host 'Press Ctrl+C to stop.'

$PreviousCoordinator = $env:GPUMATES_RPC_COORDINATOR
try {
    $env:GPUMATES_RPC_COORDINATOR = $CoordinatorIP.IPAddressToString
    & $RpcExe @RpcArguments
    $RpcExitCode = $LASTEXITCODE
}
finally {
    $env:GPUMATES_RPC_COORDINATOR = $PreviousCoordinator
    $env:LLAMA_CACHE = $PreviousLlamaCache
}
exit $RpcExitCode
