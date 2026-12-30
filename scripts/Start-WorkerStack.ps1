[CmdletBinding()]
param([string]$ConfigPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

try {
    Import-Module (Join-Path $PSScriptRoot 'GPUmates.Worker.psm1') -Force
    Start-GPUmatesWorkerServices -ConfigPath $ConfigPath
}
catch {
    Write-Host "GPUmates Worker could not start: $($_.Exception.Message)" -ForegroundColor Red
    [void](Read-Host 'Press Enter to close')
    exit 1
}
