[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
function Assert-Condition([bool]$Passed, [string]$Message) {
    if (-not $Passed) { throw $Message }
}

# Exercise only the production seed writer and controller functions. No
# installed files, administrator privileges, live services or network access.
$Source = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Install-Coordinator.ps1'))
$Begin = $Source.IndexOf('$ResolvedInstallRoot = ')
Assert-Condition ($Begin -gt 0) 'Missing installer seed writer.'
$Writer = [scriptblock]::Create('param($ScriptDirectory,$NodeName,$CoordinatorAddress,[switch]$RefreshIdentity)' +
    [Environment]::NewLine + $Source.Substring($Begin).Replace('$PSScriptRoot', '$ScriptDirectory'))
$Tokens = $null
$Errors = $null
$Ast = [Management.Automation.Language.Parser]::ParseFile(
    (Join-Path $PSScriptRoot 'Start-GPUmatesControlCenter.ps1'), [ref]$Tokens, [ref]$Errors)
if ($Errors.Count) { throw ($Errors | Out-String) }
foreach ($Statement in $Ast.EndBlock.Statements) {
    if ($Statement -is [Management.Automation.Language.FunctionDefinitionAst]) {
        . ([scriptblock]::Create($Statement.Extent.Text))
    }
}
function Set-PrivateDataRootAcl { param($Path) }
function Invoke-ElevatedSharingHelper { 'Simulated firewall success.' }
function Get-ManagedServiceState { [pscustomobject]@{ running = $false } }
$script:AutomaticStarts = 0
function Start-RouterService { $script:AutomaticStarts++ }
function Start-DashboardService { $script:AutomaticStarts++ }

$Parent = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$Root = [IO.Path]::GetFullPath((Join-Path $Parent ('gpumates-identity-' + [guid]::NewGuid().ToString('N'))))
if ([IO.Path]::GetDirectoryName($Root) -ne $Parent.TrimEnd('\')) { throw 'Unexpected test location.' }
try {
    $InstallRoot = Join-Path $Root 'install'
    $script:ProjectRoot = $InstallRoot
    $script:DataRoot = Join-Path $Root 'profile'
    $script:LogRoot = Join-Path $DataRoot 'Logs'
    $script:ConfigRoot = Join-Path $DataRoot 'Config'
    $script:NodeConfigPath = Join-Path $ConfigRoot 'telemetry-nodes.json'
    $script:ControlConfigPath = Join-Path $ConfigRoot 'control.json'
    $script:ModelPresetPath = Join-Path $ConfigRoot 'gpumates-models.ini'
    $SecretPath = Join-Path $DataRoot 'secrets.dpapi.json'
    New-Item -ItemType Directory -Path $InstallRoot -Force | Out-Null
    & $Writer $PSScriptRoot 'Old' '192.168.1.10'
    $script:NetworkConfiguration = Get-GPUmatesNetworkConfiguration -ProjectRoot $ProjectRoot
    Initialize-ControlData
    $Nodes = Read-NodeConfiguration
    $Nodes.nodes += [pscustomobject]@{ name = 'Room 2'; host = '192.168.1.20'; role = 'worker'; port = 9890 }
    Write-JsonAtomic -Path $NodeConfigPath -Value $Nodes
    $Control = Get-ControlConfiguration
    $Control.settings.autoStartRouter = $true
    $Control.settings.autoStartDashboard = $true
    $Control.settings.contextSize = 16384
    $Control.selectedWorkerIps = @('192.168.1.20')
    $Control.sharing.PSObject.Properties.Remove('identityReviewRequired')
    $Control.sharing.lanChatEnabled = $true
    $Control.sharing.chatClientIps = @('192.168.1.10','192.168.1.11','192.168.1.20')
    $Control.sharing.dashboardClientIps = @('192.168.1.10','192.168.1.11','192.168.1.30')
    Save-ControlConfiguration -Configuration $Control
    [IO.File]::WriteAllText($SecretPath, 'protected fixture')
    [IO.File]::WriteAllText($ModelPresetPath, 'model = X:/NotMounted/model.gguf')

    & $Writer $PSScriptRoot 'Default' '192.168.1.12'
    Initialize-CoordinatorNetwork
    Assert-Condition ((Get-CoordinatorDisplayName) -ceq 'Old' -and (Get-CoordinatorIPText) -eq '192.168.1.10') 'An ordinary upgrade changed the user identity.'
    Assert-Condition ((Get-ControlConfiguration).sharing.lanChatEnabled) 'Upgrade unexpectedly disabled LAN chat.'
    Write-Host '[PASS] Ordinary upgrade preserved existing identity and preferences.'

    & $Writer $PSScriptRoot 'Main PC' '192.168.1.11' -RefreshIdentity
    & $Writer $PSScriptRoot 'Main PC' '192.168.1.11'
    Assert-Condition ((Get-CoordinatorIPText) -eq '192.168.1.10') 'Setup must not write the user profile.'
    # An interrupted swap must leave the revision uncommitted for the next launch.
    $Lock = [IO.File]::Open($NodeConfigPath, 'Open', 'Read', 'Read')
    $Blocked = $false
    try { Initialize-CoordinatorNetwork }
    catch { $Blocked = $_.Exception.Message -like '*Replace*' }
    finally { $Lock.Dispose() }
    Assert-Condition ($Blocked -and -not (Read-NodeConfiguration).PSObject.Properties['identityRevision']) 'An interrupted refresh committed its revision.'
    Initialize-CoordinatorNetwork
    $Nodes = Read-NodeConfiguration
    $Control = Get-ControlConfiguration
    Assert-Condition ($Nodes.identityRevision -and $Nodes.nodes[0].name -ceq 'Main PC' -and $Nodes.nodes[0].host -eq '127.0.0.1') 'Missing refreshed local identity.'
    Assert-Condition ($Control.coordinatorIP -eq '192.168.1.11' -and $Nodes.nodes[0].displayIp -eq $Control.coordinatorIP) 'Old address remains active.'
    Assert-Condition ($Nodes.nodes.Count -eq 2 -and $Nodes.nodes[1].name -eq 'Room 2' -and $Nodes.nodes[1].port -eq 9890 -and $Control.selectedWorkerIps[0] -eq '192.168.1.20') 'A worker or its selection was lost.'
    Assert-Condition ($Control.settings.autoStartRouter -and $Control.settings.contextSize -eq 16384) 'Service preferences changed.'
    Assert-Condition ([IO.File]::ReadAllText($SecretPath) -ceq 'protected fixture' -and [IO.File]::ReadAllText($ModelPresetPath) -ceq 'model = X:/NotMounted/model.gguf') 'Keys or model library changed.'
    Assert-Condition ($Control.sharing.identityReviewRequired -and -not $Control.sharing.lanChatEnabled -and $Nodes.llama.baseUrl -eq 'http://127.0.0.1:8080' -and -not $Nodes.llama.PSObject.Properties['publicUrl']) 'Sharing must wait for review.'
    Assert-Condition (($Control.sharing.chatClientIps -join ',') -eq '192.168.1.20' -and ($Control.sharing.dashboardClientIps -join ',') -eq '192.168.1.30') 'Old or new self address retained as a client.'
    Initialize-CoordinatorNetwork
    Assert-Condition (((Read-NodeConfiguration).dashboard.allowedClientIps -join ',') -eq '192.168.1.11') 'Unreviewed dashboard access resumed after relaunch.'
    Start-AutomaticServices
    Assert-Condition ($script:AutomaticStarts -eq 0) 'Services connected to saved addresses before review.'
    Write-Host '[PASS] Role change survives another update before first launch. Only the local identity changes and network sharing waits for review.'

    Apply-SharingConfiguration -Enabled $true -ChatClientIps @('192.168.1.20') -DashboardClientIps @('192.168.1.30') | Out-Null
    Initialize-CoordinatorNetwork
    $Reviewed = Read-NodeConfiguration
    Start-AutomaticServices
    Assert-Condition ($script:AutomaticStarts -eq 2) 'Automatic startup did not resume after review.'
    Assert-Condition (-not (Get-ControlConfiguration).sharing.identityReviewRequired -and $Reviewed.llama.publicUrl -eq 'http://192.168.1.11:8080' -and ($Reviewed.dashboard.allowedClientIps -join ',') -eq '192.168.1.11,192.168.1.30') 'Reviewed sharing settings failed to persist.'
    Write-Host '[PASS] Refresh runs once per profile and reapplying Sharing restores the reviewed client list.'

    & $Writer $PSScriptRoot 'New main' '192.168.1.20' -RefreshIdentity
    Initialize-CoordinatorNetwork
    $Updated = Get-ControlConfiguration
    Assert-Condition ($Updated.coordinatorIP -eq '192.168.1.20' -and $Updated.selectedWorkerIps.Count -eq 0 -and (Read-NodeConfiguration).nodes.Count -eq 2) 'A former worker now sharing the local IP must remain editable but deselected.'
    Write-Host '[PASS] A second role change deselects a worker whose former address belongs to the main PC.'
}
finally {
    if (Test-Path -LiteralPath $Root) { Remove-Item -LiteralPath $Root -Recurse -Force }
}
