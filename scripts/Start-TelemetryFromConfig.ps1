[CmdletBinding()]
param(
    [string]$ConfigPath,
    [string]$AccessToken = $env:GPUMATES_AGENT_KEY
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-WorkerAgentKey {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Net.IPAddress]$CoordinatorIP,
        [Parameter(Mandatory)][string]$SecretPath,
        [AllowNull()][AllowEmptyString()][string]$AccessToken,
        [switch]$RetryPrompt
    )

    if ($CoordinatorIP.AddressFamily -ne [Net.Sockets.AddressFamily]::InterNetwork) {
        throw 'CoordinatorIP must be an IPv4 address.'
    }
    $CoordinatorAddress = $CoordinatorIP.IPAddressToString
    if (-not [string]::IsNullOrWhiteSpace($AccessToken)) {
        if ($AccessToken.Length -lt 24 -or $AccessToken -cne $AccessToken.Trim()) {
            throw 'AgentKey must contain at least 24 characters without leading or trailing spaces.'
        }
        Write-Host "Using the supplied AgentKey for main PC $CoordinatorAddress. Saved credentials were not used."
        return $AccessToken
    }

    if (Test-Path -LiteralPath $SecretPath -PathType Leaf) {
        $SavedText = $null
        $SavedCredential = $null
        $SecureCredential = $null
        try {
            $ProtectedText = (Get-Content -LiteralPath $SecretPath -Raw -ErrorAction Stop).Trim()
            $SecureCredential = ConvertTo-SecureString -String $ProtectedText -ErrorAction Stop
            $SavedText = [Net.NetworkCredential]::new('', $SecureCredential).Password
            if ($SavedText.TrimStart().StartsWith('{')) {
                $SavedCredential = $SavedText | ConvertFrom-Json -ErrorAction Stop
                $VersionProperty = $SavedCredential.PSObject.Properties['schemaVersion']
                $CoordinatorProperty = $SavedCredential.PSObject.Properties['coordinatorIP']
                $KeyProperty = $SavedCredential.PSObject.Properties['agentKey']
                $SavedCoordinatorIP = $null
                if ($null -eq $VersionProperty -or $VersionProperty.Value -ne 1 -or
                    $null -eq $CoordinatorProperty -or $CoordinatorProperty.Value -isnot [string] -or
                    -not [Net.IPAddress]::TryParse($CoordinatorProperty.Value, [ref]$SavedCoordinatorIP) -or
                    $SavedCoordinatorIP.AddressFamily -ne [Net.Sockets.AddressFamily]::InterNetwork -or
                    $null -eq $KeyProperty -or $KeyProperty.Value -isnot [string] -or
                    [string]::IsNullOrWhiteSpace($KeyProperty.Value) -or $KeyProperty.Value.Length -lt 24 -or
                    $KeyProperty.Value -cne $KeyProperty.Value.Trim()) {
                    throw 'The saved credential has an unsupported format.'
                }
                if ($SavedCoordinatorIP.Equals($CoordinatorIP)) {
                    Write-Host "Using the saved AgentKey for main PC $CoordinatorAddress."
                    return [string]$KeyProperty.Value
                }
                Write-Host "Main PC changed to $CoordinatorAddress. Enter its AgentKey to join this group."
            }
            else {
                # Old releases stored just a key, so its original group cannot be
                # identified safely after an upgrade or Coordinator change.
                Write-Host "The saved AgentKey has no main PC identity. Enter the AgentKey for $CoordinatorAddress once to confirm this group."
            }
        }
        catch {
            Write-Host "The saved AgentKey could not be read for this Windows user. Enter the AgentKey for main PC $CoordinatorAddress again."
        }
        finally {
            $SavedText = $null
            $SavedCredential = $null
            if ($null -ne $SecureCredential) { $SecureCredential.Dispose() }
            $SecureCredential = $null
            $KeyProperty = $null
        }
    }

    while ($true) {
        $PromptedSecret = Read-Host -AsSecureString "Paste AgentKey for main PC $CoordinatorAddress (press Enter with no key to cancel)"
        try { $Key = [Net.NetworkCredential]::new('', $PromptedSecret).Password }
        finally { if ($null -ne $PromptedSecret) { $PromptedSecret.Dispose() } }
        if ([string]::IsNullOrWhiteSpace($Key)) { return }
        if ($Key.Length -ge 24 -and $Key -ceq $Key.Trim()) { break }
        $Message = 'Paste at least 24 characters without spaces at the beginning or end.'
        if (-not $RetryPrompt) { throw $Message }
        Write-Warning $Message
    }

    $FullSecretPath = [IO.Path]::GetFullPath($SecretPath)
    $SecretDirectory = Split-Path -Parent $FullSecretPath
    New-Item -ItemType Directory -Path $SecretDirectory -Force | Out-Null
    $TemporaryPath = Join-Path $SecretDirectory ('.agent-key-' + [Guid]::NewGuid().ToString('N') + '.tmp')
    $CredentialJson = $null
    $SecureCredential = $null
    try {
        $CredentialJson = [ordered]@{
            schemaVersion = 1
            coordinatorIP = $CoordinatorAddress
            agentKey = $Key
        } | ConvertTo-Json -Compress
        $SecureCredential = ConvertTo-SecureString -String $CredentialJson -AsPlainText -Force
        $ProtectedText = $SecureCredential | ConvertFrom-SecureString
        [IO.File]::WriteAllText($TemporaryPath, $ProtectedText, [Text.Encoding]::ASCII)
        Move-Item -LiteralPath $TemporaryPath -Destination $FullSecretPath -Force
        Write-Host "AgentKey saved for main PC $CoordinatorAddress, protected for Windows user $env:USERNAME."
        return $Key
    }
    finally {
        $Key = $null
        $CredentialJson = $null
        if ($null -ne $SecureCredential) { $SecureCredential.Dispose() }
        $SecureCredential = $null
        if (Test-Path -LiteralPath $TemporaryPath -PathType Leaf) {
            Remove-Item -LiteralPath $TemporaryPath -Force
        }
    }
}

Import-Module (Join-Path $PSScriptRoot 'GPUmates.Worker.psm1') -Force
$Configuration = Get-GPUmatesWorkerConfiguration -ConfigPath $ConfigPath
$Guard = New-GPUmatesWorkerGuard -WorkerIP $Configuration.workerIP -Port $Configuration.telemetryPort
if ($null -eq $Guard) {
    Write-Host 'The telemetry window is already open.'
    exit 0
}

try {
    $Host.UI.RawUI.WindowTitle = "GPUmates | $($Configuration.nodeName) | Telemetry"
    Write-Host "Worker: $($Configuration.nodeName) ($($Configuration.workerIP))"
    Write-Host "Coordinator: $($Configuration.coordinatorIP)"
    $SecretDirectory = Join-Path $env:LOCALAPPDATA 'GPUmates\Worker'
    $SecretPath = Join-Path $SecretDirectory 'agent-key.dpapi'
    $AccessToken = Get-WorkerAgentKey -CoordinatorIP ([System.Net.IPAddress]$Configuration.coordinatorIP) `
        -SecretPath $SecretPath -AccessToken $AccessToken -RetryPrompt
    if ([string]::IsNullOrWhiteSpace($AccessToken)) {
        Write-Host 'Telemetry cancelled. Start GPUmates Worker again to enter a key.'
        exit 0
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
    $Guard.Dispose()
}
