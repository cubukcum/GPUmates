[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$InstallRoot,
    [Parameter(Mandatory)][ValidateSet('coordinator', 'worker')][string]$InstalledRole,
    [string]$ErrorPath,
    [switch]$AfterRemoval
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Setup extracts this script to its private temporary directory. Never load
# modules or execute code from the installation being replaced.
function Get-RegisteredGPUmatesRole {
    $Hive = [Microsoft.Win32.RegistryKey]::OpenBaseKey('LocalMachine', 'Registry64')
    try {
        $Key = $Hive.OpenSubKey('SOFTWARE\GPUmates\Unified')
        if ($null -ne $Key) {
            try { return $Key.GetValue('InstallRole', $null, 'DoNotExpandEnvironmentNames') }
            finally { $Key.Dispose() }
        }
    }
    finally { $Hive.Dispose() }
}

function Assert-ProtectedGPUmatesPath {
    param([string]$Path, [switch]$VolumeRoot)

    if ([IO.File]::GetAttributes($Path) -band [IO.FileAttributes]::ReparsePoint) { throw 'Unexpected link.' }
    $Acl = Get-Acl -LiteralPath $Path -ErrorAction Stop
    # Local System, Administrators and TrustedInstaller. Match SIDs on all locales.
    $Trusted = @('S-1-5-18', 'S-1-5-32-544', 'S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464')
    $Sid = [Security.Principal.SecurityIdentifier]
    if ($Acl.GetOwner($Sid).Value -notin $Trusted) { throw 'Untrusted owner.' }
    # The volume root normally allows users to create their own top-level folders.
    $Unsafe = [int][Security.AccessControl.FileSystemRights]'Delete,DeleteSubdirectoriesAndFiles,ChangePermissions,TakeOwnership'
    if (-not $VolumeRoot) { $Unsafe = $Unsafe -bor [int][Security.AccessControl.FileSystemRights]::Write }
    $Rules = $Acl.GetAccessRules($true, $true, $Sid)
    if (-not $Rules.Count) { throw 'Missing access rules.' }
    foreach ($Rule in $Rules) {
        if ($Rule.AccessControlType -ne 'Allow' -or $Rule.IdentityReference.Value -in $Trusted -or
            ($Rule.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly)) { continue }
        # Include GENERIC_ALL and GENERIC_WRITE on explicit permissions.
        if ([int]$Rule.FileSystemRights -band ($Unsafe -bor 0x50000000)) { throw 'Untrusted write access.' }
    }
}

function Assert-ProtectedGPUmatesRemoval {
    param([string]$Root, [string]$Role)

    try {
        $Scripts = Join-Path $Root 'scripts'
        for ($Dir = [IO.DirectoryInfo]::new($Scripts); $null -ne $Dir; $Dir = $Dir.Parent) {
            Assert-ProtectedGPUmatesPath $Dir.FullName -VolumeRoot:($null -eq $Dir.Parent)
        }
        Assert-ProtectedGPUmatesPath (Join-Path $Root 'install-role.txt')
        $Uninstallers = @(Get-ChildItem -LiteralPath $Root -File -Force | Where-Object { $_.Name -match '^unins[0-9]{3}\.exe$' })
        if (-not $Uninstallers.Count) { throw 'Missing uninstaller.' }
        foreach ($File in $Uninstallers) {
            Assert-ProtectedGPUmatesPath $File.FullName
            Assert-ProtectedGPUmatesPath ([IO.Path]::ChangeExtension($File.FullName, 'dat'))
        }
        Assert-ProtectedGPUmatesPath (Join-Path $Scripts 'Uninstall-GPUmatesRole.ps1')
        Assert-ProtectedGPUmatesPath (Join-Path $Scripts "Uninstall-$Role.ps1")
        foreach ($File in Get-ChildItem -LiteralPath $Scripts -File -Force) {
            if ($File.Name -match '^Configure-.+Firewall\.ps1$|\.psm1$') { Assert-ProtectedGPUmatesPath $File.FullName }
        }
    }
    catch {
        throw 'Setup could not verify protected files and permissions for the old uninstaller. Ask an administrator to repair the installation before switching roles.'
    }
}

function Assert-GPUmatesRoleStopped {
    param([string]$Root, [string]$Role)

    $Executables = @{
        'llama-server.exe' = Join-Path $Root 'runtime\llama-server.exe'
        'ggml-rpc-server.exe' = Join-Path $Root 'runtime\ggml-rpc-server.exe'
        'GPUmates-Coordinator.exe' = Join-Path $Root 'GPUmates-Coordinator.exe'
    }
    $Scripts = @(
        'Start-GPUmatesControlCenter', 'Start-GPUmatesDashboard', 'Start-ModelRouter',
        'Start-ModelRouterFromControl', 'Start-Coordinator', 'Apply-CoordinatorSharing',
        'Start-Worker', 'Start-WorkerStack', 'Start-WorkerFromConfig', 'Start-TelemetryFromConfig',
        'Start-TelemetryAgent', 'Show-WorkerStatus', 'Set-WorkerCache', 'Clear-WorkerAgentKey'
    )
    $ScriptPath = [regex]::Escape((Join-Path $Root 'scripts\')) + '(?:' + ($Scripts -join '|') + ')\.ps1'
    $FileArgument = '(?:^|\s)-File\s+(?:"' + $ScriptPath + '"|' + $ScriptPath + ')(?=\s|$)'
    $Names = @('powershell.exe', 'pwsh.exe') + @($Executables.Keys)
    $Filter = ($Names | ForEach-Object { "Name = '$_'" }) -join ' OR '
    try { $Processes = @(Get-CimInstance Win32_Process -Filter $Filter -ErrorAction Stop) }
    catch { throw 'Setup could not check running processes. Close GPUmates and retry Setup as Administrator.' }

    foreach ($Process in $Processes) {
        if ($Process.Name -in @('powershell.exe', 'pwsh.exe')) {
            if ([string]$Process.CommandLine -notmatch $FileArgument) { continue }
        }
        elseif (-not $Executables.ContainsKey($Process.Name) -or
            -not [string]::Equals($Process.ExecutablePath, $Executables[$Process.Name], [StringComparison]::OrdinalIgnoreCase)) {
            continue
        }
        if ($Role -eq 'coordinator') {
            throw 'GPUmates is running. Finish any jobs, choose Devices > Stop all, then Settings > Shut down Control Center and retry Setup. Closing the browser tab alone leaves it running.'
        }
        throw 'GPUmates is running. Finish any jobs and close the RPC, telemetry and other GPUmates worker windows, then retry Setup.'
    }
}

function Assert-GPUmatesRulesRemoved {
    param([string]$Root, [string]$Role)

    $Pattern = if ($Role -eq 'coordinator') { '^GPUmates-(LlamaAPI|Dashboard)-[0-9]+$' }
               else { '^GPUmates-(LlamaRPC|GPUMetrics)-[0-9]+$' }
    $RemainingRule = $null
    try {
        # Enumerating the local store keeps a missing rule distinct from a
        # failed query. The uninstaller leaves other installations' API rules.
        $Rules = Get-NetFirewallRule -All -PolicyStore PersistentStore -ErrorAction Stop |
            Where-Object { $_.Direction -eq 'Inbound' -and $_.Name -match $Pattern }
        foreach ($Rule in $Rules) {
            if ($Rule.Name -like 'GPUmates-LlamaAPI-*') {
                $Applications = @(Get-NetFirewallApplicationFilter -AssociatedNetFirewallRule $Rule -ErrorAction Stop)
                if ($Applications.Count -eq 1 -and $Applications[0].Program -and
                    $Applications[0].Program -notin @('Any', (Join-Path $Root 'runtime\llama-server.exe'))) { continue }
            }
            $RemainingRule = $Rule.Name
            break
        }
    }
    catch { throw 'Setup could not verify the old Windows Firewall rules. Check Windows Firewall and retry Setup as Administrator.' }
    if ($RemainingRule) {
        throw "The old inbound rule $RemainingRule remains. Review it in Windows Defender Firewall with Advanced Security before retrying Setup."
    }
}

function Assert-GPUmatesRoleChange {
    param([string]$Root, [string]$Role, [switch]$Removed)

    try {
        $Root = [IO.Path]::GetFullPath($Root)
        $Marker = Join-Path $Root 'install-role.txt'
        $MarkerExists = Test-Path -LiteralPath $Marker -ErrorAction Stop
        $Registered = Get-RegisteredGPUmatesRole
        if (-not $Removed -and $MarkerExists) { $MarkerRole = [IO.File]::ReadAllText($Marker).Trim() }
    }
    catch { throw 'Setup could not verify the installed GPUmates role. Repair the current installation before changing roles.' }

    if ($Removed) {
        if ($MarkerExists -or $null -ne $Registered) {
            throw 'The old GPUmates installation was not fully removed. Check Windows Settings > Apps > Installed apps, then retry Setup.'
        }
    }
    elseif (-not $MarkerExists -or $MarkerRole -ne $Role -or $Registered -ne $Role) {
        throw 'The GPUmates installation folder and registered role do not agree. Repair the current installation before changing roles.'
    }
    Assert-GPUmatesRoleStopped -Root $Root -Role $Role
    if ($Removed) { Assert-GPUmatesRulesRemoved -Root $Root -Role $Role }
    else { Assert-ProtectedGPUmatesRemoval -Root $Root -Role $Role }
}

try {
    Assert-GPUmatesRoleChange -Root $InstallRoot -Role $InstalledRole -Removed:$AfterRemoval
}
catch {
    if ($ErrorPath) { [IO.File]::WriteAllText($ErrorPath, $_.Exception.Message) }
    else { Write-Host $_.Exception.Message }
    exit 1
}
