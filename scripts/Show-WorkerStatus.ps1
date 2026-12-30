[CmdletBinding()]
param([string]$ConfigPath, [switch]$Interactive)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Show-LocalGpu {
    try {
        $Rows = @(& nvidia-smi.exe --query-gpu=index,name,utilization.gpu,memory.used,memory.total,temperature.gpu --format=csv,noheader,nounits 2>$null)
        if ($LASTEXITCODE -ne 0 -or $Rows.Count -eq 0) { throw 'No GPU reported.' }
        foreach ($Row in $Rows) {
            $Gpu = $Row -split ',\s*'
            if ($Gpu.Count -ne 6) { Write-Host "GPU: $Row"; continue }
            Write-Host ("GPU {0}  {1}  |  {2}%  |  {3}/{4} MiB  |  {5} C" -f $Gpu)
        }
    }
    catch {
        Write-Warning 'GPU metrics unavailable. Check the NVIDIA driver and run nvidia-smi.'
    }
}

function Show-LocalWorker {
    param($Status)
    $Config = $Status.config
    Write-Host "GPUmates Worker  |  $($Config.nodeName)  |  $(Get-Date -Format 'HH:mm:ss')" -ForegroundColor Cyan
    Write-Host "This PC        $($Config.workerIP)"
    Write-Host "Coordinator    $($Config.coordinatorIP)"
    Write-Host ''
    foreach ($Service in @('RPC', 'Telemetry')) {
        $Color = switch ($Status.$Service) {
            'RUNNING'  { 'Green' }
            'CONFLICT' { 'Red' }
            default    { 'Yellow' }
        }
        Write-Host ('{0,-14} TCP {1,-6} {2}' -f $Service, $Config.($Service + 'Port'), $Status.$Service) -ForegroundColor $Color
    }
    Write-Host "Tensor cache   $(if ($Config.cacheEnabled) { 'Enabled' } else { 'Disabled' })"
    Show-LocalGpu
    Write-Host ''
    if (-not $Status.assigned) {
        Write-Warning 'The saved worker IP is missing. Check your LAN or run Setup with the current IP, then update the coordinator.'
    }
    elseif ('CONFLICT' -in @($Status.rpc, $Status.telemetry)) {
        Write-Warning 'The port owner could not be verified. Close conflicting windows before starting GPUmates.'
    }
    elseif ($Status.telemetry -eq 'STARTING') {
        Write-Host 'Check the telemetry window for an AgentKey prompt.'
    }
    elseif ('STOPPED' -in @($Status.rpc, $Status.telemetry)) {
        Write-Host 'Start GPUmates Worker to open missing windows. Keep both open while sharing this GPU.'
    }
    else {
        Write-Host 'Both services are listening locally. Check connectivity on the coordinator.'
    }
    Write-Host "Worker details for the coordinator: $($Config.nodeName) $($Config.workerIP)"
}

try {
    Import-Module (Join-Path $PSScriptRoot 'GPUmates.Worker.psm1') -Force
    if ($Interactive) { $Host.UI.RawUI.WindowTitle = 'GPUmates | Worker status' }
    do {
        $Status = Get-GPUmatesWorkerStatus -ConfigPath $ConfigPath
        if ($Interactive) { Clear-Host }
        Show-LocalWorker -Status $Status
        if (-not $Interactive) { return }
        Write-Host ''
        Write-Host '[R] Refresh   [S] Start missing   [C] Copy details   [T] Cache   [Q] Quit'
        do {
            $Refresh = $false
            $Choice = (Read-Host 'Choose an action').Trim().ToUpperInvariant()
            try {
                switch ($Choice) {
                    'R' { $Refresh = $true }
                    'S' {
                        Start-GPUmatesWorkerServices -ConfigPath $Status.config.path
                        Write-Host 'Refresh after the windows finish opening.'
                    }
                    'C' {
                        Set-Clipboard -Value "$($Status.config.nodeName) $($Status.config.workerIP)"
                        Write-Host 'Copied the worker name and IP. On the main PC, paste into Devices > Add worker > Worker name.'
                    }
                    'T' {
                        & (Join-Path $PSScriptRoot 'Set-WorkerCache.ps1') -ConfigPath $Status.config.path
                        $Refresh = $true
                    }
                    'Q' { return }
                    default { Write-Host 'Choose R, S, C, T or Q.' }
                }
            }
            catch {
                Write-Host $_.Exception.Message -ForegroundColor Red
            }
        } until ($Refresh)
    } while ($Interactive)
}
catch {
    if (-not $Interactive) { throw }
    Write-Host $_.Exception.Message -ForegroundColor Red
    [void](Read-Host 'Press Enter to close')
    exit 1
}
