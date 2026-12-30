[CmdletBinding()]
param(
    [string]$ConfigPath,
    [string]$AccessToken = $env:GPUMATES_AGENT_KEY
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Import-Module (Join-Path $PSScriptRoot 'GPUmates.Worker.psm1') -Force
$Configuration = Get-GPUmatesWorkerConfiguration -ConfigPath $ConfigPath
$Guard = New-GPUmatesWorkerGuard -WorkerIP $Configuration.workerIP -Port $Configuration.telemetryPort
if ($null -eq $Guard) {
    Write-Host 'The telemetry window is already open.'
    exit 0
}

$SecureToken = $null
try {
    $Host.UI.RawUI.WindowTitle = "GPUmates | $($Configuration.nodeName) | Telemetry"
    Write-Host "Worker: $($Configuration.nodeName) ($($Configuration.workerIP))"
    Write-Host "Coordinator: $($Configuration.coordinatorIP)"
    $SecretDirectory = Join-Path $env:LOCALAPPDATA 'GPUmates\Worker'
    $SecretPath = Join-Path $SecretDirectory 'agent-key.dpapi'
    if ([string]::IsNullOrWhiteSpace($AccessToken) -and (Test-Path -LiteralPath $SecretPath -PathType Leaf)) {
        try {
            $ProtectedText = (Get-Content -LiteralPath $SecretPath -Raw -ErrorAction Stop).Trim()
            $SecureToken = ConvertTo-SecureString -String $ProtectedText -ErrorAction Stop
            $AccessToken = [Net.NetworkCredential]::new('', $SecureToken).Password
            Write-Host "Using the DPAPI-protected AgentKey for user $env:USERNAME."
        }
        catch {
            throw "The saved AgentKey cannot be decrypted by this Windows user. Use the 'Forget saved AgentKey' shortcut, then try again."
        }
    }

    if ([string]::IsNullOrWhiteSpace($AccessToken)) {
        Write-Host 'Use the AgentKey from the coordinator. Windows saves it for this account.'
        while ($true) {
            $SecureToken = Read-Host -AsSecureString 'Paste AgentKey (press Enter with no key to cancel)'
            $AccessToken = [Net.NetworkCredential]::new('', $SecureToken).Password
            if ([string]::IsNullOrWhiteSpace($AccessToken)) {
                Write-Host 'Telemetry cancelled. Start GPUmates Worker again to enter a key.'
                exit 0
            }
            if ($AccessToken.Length -ge 24 -and $AccessToken -ceq $AccessToken.Trim()) { break }
            $SecureToken.Dispose()
            Write-Warning 'Paste at least 24 characters without spaces at the beginning or end.'
        }
        New-Item -ItemType Directory -Path $SecretDirectory -Force | Out-Null
        $SecureToken | ConvertFrom-SecureString | Set-Content -LiteralPath $SecretPath -Encoding ASCII
        Write-Host "AgentKey saved with Windows DPAPI for user $env:USERNAME."
    }
    elseif ($AccessToken.Length -lt 24) {
        throw 'AgentKey must contain at least 24 characters.'
    }

    $Arguments = @{
        ListenIP        = [Net.IPAddress]$Configuration.workerIP
        AllowedClientIP = [Net.IPAddress]$Configuration.coordinatorIP
        Port            = $Configuration.telemetryPort
        NodeName        = $Configuration.nodeName
        AccessToken     = $AccessToken
    }
    & (Join-Path $PSScriptRoot 'Start-TelemetryAgent.ps1') @Arguments
}
finally {
    $Arguments = $null
    $AccessToken = $null
    if ($null -ne $SecureToken) { $SecureToken.Dispose() }
    $Guard.Dispose()
}

