[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Load the production checks without invoking the Setup entry point. Use only a
# temporary marker and fixtures, never the installed role, services or firewall.
$Source = Join-Path $PSScriptRoot 'Test-GPUmatesRoleChange.ps1'
$Tokens = $null
$Errors = $null
$Ast = [Management.Automation.Language.Parser]::ParseFile($Source, [ref]$Tokens, [ref]$Errors)
if ($Errors.Count) { throw ($Errors | Out-String) }
foreach ($Statement in $Ast.EndBlock.Statements) {
    if ($Statement -is [Management.Automation.Language.FunctionDefinitionAst] -and $Statement.Name -like 'Assert-*') {
        . ([scriptblock]::Create($Statement.Extent.Text))
    }
}

$script:Processes = @()
$script:Firewall = @()
$script:Failure = ''
$script:Registration = $null
function Get-RegisteredGPUmatesRole {
    if ($script:Failure -eq 'registry') { throw 'registry detail' }
    return $script:Registration
}
function Get-CimInstance {
    param($ClassName, $Filter, $ErrorAction)
    if ($script:Failure -eq 'processes') { throw 'process detail' }
    foreach ($Process in $script:Processes) {
        if ($Filter.Contains("Name = '$($Process.Name)'")) { $Process }
    }
}
function Get-NetFirewallRule {
    param([switch]$All, $PolicyStore, $ErrorAction)
    if ($script:Failure -eq 'rules') { throw 'firewall detail' }
    return $script:Firewall
}
function Get-NetFirewallApplicationFilter {
    param($AssociatedNetFirewallRule, $ErrorAction)
    if ($script:Failure -eq 'applications') { throw 'application detail' }
    return [pscustomobject]@{ Program = $AssociatedNetFirewallRule.Program }
}
function Assert-Rejected {
    param([scriptblock]$Action, [string]$Message)
    try { & $Action }
    catch {
        if ($_.Exception.Message -notlike $Message) { throw "Unexpected rejection: $($_.Exception.Message)" }
        return
    }
    throw "Expected rejection matching $Message"
}

$Root = Join-Path ([IO.Path]::GetTempPath()) ('GPUmates role (test) ' + [Guid]::NewGuid().ToString('N'))
$Marker = Join-Path $Root 'install-role.txt'
New-Item -ItemType Directory -Path $Root | Out-Null
try {
    # Synthetic security descriptors only. Never change ownership or permissions.
    function Get-Acl {
        param($LiteralPath, $ErrorAction)
        $Acl = [Security.AccessControl.DirectorySecurity]::new()
        $Acl.SetSecurityDescriptorSddlForm($script:Descriptor)
        return $Acl
    }
    $script:Descriptor = 'O:BAG:BAD:(A;;FA;;;SY)(A;;FA;;;BA)(A;;FRFX;;;BU)(A;OICIIO;GA;;;CO)'
    Assert-ProtectedGPUmatesPath $Root
    $script:Descriptor = 'O:SYG:SYD:(A;;FA;;;SY)(A;;0x4;;;AU)'
    Assert-ProtectedGPUmatesPath $Root -VolumeRoot
    Assert-Rejected { Assert-ProtectedGPUmatesPath $Root } '*write access*'
    $script:Descriptor = 'O:BUG:BAD:(A;;FA;;;SY)(A;;FR;;;BU)'
    Assert-Rejected { Assert-ProtectedGPUmatesPath $Root } '*owner*'
    foreach ($Access in 'GA','GW','FW','SD','WD','WO','0x40') {
        $script:Descriptor = "O:BAG:BAD:(A;;FA;;;SY)(A;;$Access;;;WD)"
        Assert-Rejected { Assert-ProtectedGPUmatesPath $Root } '*write access*'
    }
    Assert-Rejected { Assert-ProtectedGPUmatesRemoval $Root worker } '*protected files*'
    Write-Host '[PASS] Protected paths allow standard admin ACLs and reject untrusted ownership, writes, deletion and ACL changes.'
    # The remaining fixtures simulate a trusted installation in the temporary folder.
    function Assert-ProtectedGPUmatesRemoval {
        param($Root, $Role)
        if ($script:Failure -eq 'permissions') { throw 'Untrusted installation.' }
    }
    foreach ($Role in 'coordinator','worker') {
        $script:Registration = $Role
        $Check = { Assert-GPUmatesRoleChange -Root $Root -Role $Role }
        $CheckRemoved = { Assert-GPUmatesRoleChange -Root $Root -Role $Role -Removed }
        Assert-Rejected $Check '*do not agree*'
        [IO.File]::WriteAllText($Marker, 'other')
        Assert-Rejected $Check '*do not agree*'
        [IO.File]::WriteAllText($Marker, $Role.ToUpperInvariant() + [Environment]::NewLine)
        $script:Registration = 'unknown'
        Assert-Rejected $Check '*do not agree*'
        $script:Registration = $Role
        & $Check
        $script:Failure = 'registry'
        Assert-Rejected $Check '*could not verify the installed*'
        $script:Failure = 'processes'
        Assert-Rejected $Check '*could not check running*'
        $script:Failure = 'permissions'
        Assert-Rejected $Check '*Untrusted installation*'
        $script:Failure = ''

        $Hint = if ($Role -eq 'coordinator') { '*Stop all*Shut down Control Center*' } else { '*RPC*telemetry*' }
        foreach ($Script in 'Start-GPUmatesControlCenter','Start-GPUmatesDashboard','Start-ModelRouterFromControl',
                 'Start-WorkerStack','Start-WorkerFromConfig','Start-TelemetryFromConfig','Start-TelemetryAgent','Show-WorkerStatus') {
            $Path = Join-Path $Root "scripts\$Script.ps1"
            $script:Processes = @([pscustomobject]@{ Name = 'powershell.exe'; CommandLine = '-NoProfile -File "' + $Path.ToUpperInvariant() + '" -Port 18091' })
            Assert-Rejected $Check $Hint
        }
        foreach ($Path in 'runtime\llama-server.exe','runtime\ggml-rpc-server.exe','GPUmates-Coordinator.exe') {
            $script:Processes = @([pscustomobject]@{ Name = [IO.Path]::GetFileName($Path); ExecutablePath = (Join-Path $Root $Path).ToUpperInvariant() })
            Assert-Rejected $Check $Hint
        }
        $script:Processes = @(
            [pscustomobject]@{ Name = 'pwsh.exe'; CommandLine = '-File "' + $Root + '\scripts\Start-WorkerStack.ps1.bak"' },
            [pscustomobject]@{ Name = 'powershell.exe'; CommandLine = '-File "' + $Root + '-other\scripts\Start-WorkerStack.ps1"' },
            [pscustomobject]@{ Name = 'llama-server.exe'; ExecutablePath = $Root + '-other\runtime\llama-server.exe' }
        )
        & $Check
        Write-Host "[PASS] $Role identity, exact process ownership and error reporting."

        $script:Registration = $null
        Assert-Rejected $CheckRemoved '*not fully removed*'
        Remove-Item -LiteralPath $Marker
        $script:Registration = $Role
        Assert-Rejected $CheckRemoved '*not fully removed*'
        $script:Registration = $null
        $script:Processes = @([pscustomobject]@{ Name = 'pwsh.exe'; CommandLine = '-File "' + $Root + '\scripts\Start-WorkerStack.ps1"' })
        Assert-Rejected $CheckRemoved $Hint
        $script:Processes = @()
        $script:Failure = 'rules'
        Assert-Rejected $CheckRemoved '*could not verify the old Windows Firewall rules*'
        $script:Failure = ''
        $Families = if ($Role -eq 'coordinator') { 'LlamaAPI','Dashboard' } else { 'LlamaRPC','GPUMetrics' }
        foreach ($Family in $Families) {
            $Rule = [pscustomobject]@{ Name = "GPUmates-$Family-28088"; Direction = 'Inbound'; Program = "$Root\runtime\llama-server.exe" }
            $script:Firewall = @($Rule)
            Assert-Rejected $CheckRemoved "*$($Rule.Name)*remains*"
            if ($Family -eq 'LlamaAPI') {
                $script:Failure = 'applications'
                Assert-Rejected $CheckRemoved '*could not verify the old Windows Firewall rules*'
                $script:Failure = ''
                $Rule.Program = "$Root-other\runtime\llama-server.exe"
                & $CheckRemoved
                $Rule.Program = 'Any'
                Assert-Rejected $CheckRemoved '*inbound rule*'
            }
            $Rule.Direction = 'Outbound'
            & $CheckRemoved
            $Rule.Direction = 'Inbound'
            $Rule.Name += '-custom'
            & $CheckRemoved
        }
        $OtherRule = if ($Role -eq 'coordinator') { 'GPUmates-LlamaRPC-50052' } else { 'GPUmates-Dashboard-8090' }
        $script:Firewall = @([pscustomobject]@{ Name = $OtherRule; Direction = 'Inbound' })
        & $CheckRemoved
        $script:Firewall = @()
        & $CheckRemoved
        Write-Host "[PASS] $Role removal requires a clean marker, registration, process list and inbound rules."
    }
}
finally {
    if (Test-Path -LiteralPath $Marker -PathType Leaf) { Remove-Item -LiteralPath $Marker }
    [IO.Directory]::Delete($Root)
}
