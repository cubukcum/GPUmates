[CmdletBinding()]
param([string]$ConfigPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Import-Module (Join-Path $PSScriptRoot 'GPUmates.Worker.psm1') -Force
$Configuration = Get-GPUmatesWorkerConfiguration -ConfigPath $ConfigPath
$Guard = New-GPUmatesWorkerGuard -WorkerIP $Configuration.workerIP -Port $Configuration.rpcPort
if ($null -eq $Guard) {
    Write-Host 'The RPC worker window is already open.'
    exit 0
}
try {
    $Host.UI.RawUI.WindowTitle = "GPUmates | $($Configuration.nodeName) | RPC"
    Write-Host "Node: $($Configuration.nodeName)"
    Write-Host "Coordinator: $($Configuration.coordinatorIP)"
    $WorkerArguments = @{
        WorkerIP     = [Net.IPAddress]$Configuration.workerIP
        CoordinatorIP = [Net.IPAddress]$Configuration.coordinatorIP
        Port         = $Configuration.rpcPort
        EnableCache  = $Configuration.cacheEnabled
        DisableCache = -not $Configuration.cacheEnabled
    }
    & (Join-Path $PSScriptRoot 'Start-Worker.ps1') @WorkerArguments
    exit $LASTEXITCODE
}
finally {
    $Guard.Dispose()
}
