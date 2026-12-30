[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$Source = Get-Content -LiteralPath (Join-Path $Root 'installer\unified\GPUmatesUnified.iss') -Raw
if ($Source -notmatch '(?m)^#define AppVersion "(\d+\.\d+\.\d+)"') { throw 'No installer version.' }
$Version = $Matches[1]
$Setup = Get-Item -LiteralPath (Join-Path $Root "dist\installer\GPUmates-Setup-$Version.exe")
if ($Setup.VersionInfo.FileVersion.Trim() -ne "$Version.0" -or $Setup.VersionInfo.ProductVersion.Trim() -ne $Version) {
    throw 'Installer version resource mismatch.'
}
$Hash = (Get-FileHash -LiteralPath $Setup.FullName -Algorithm SHA256).Hash
if ((Get-Content -LiteralPath "$($Setup.FullName).sha256" -Raw).Trim() -ne "$Hash  $($Setup.Name)") {
    throw 'Installer checksum or file name mismatch.'
}
Write-Host "[PASS] Windows installer version $Version and SHA-256 sidecar."

foreach ($Guard in 'Test-CoordinatorInstallReady.ps1','Test-WorkerInstallReady.ps1','Test-GPUmatesRoleChange.ps1','Detect-WorkerIP.ps1',
        'Stop-GPUmatesForUpdate.ps1','Request-ControlCenterExit.ps1') {
    if (-not $Source.Contains(('\scripts\{0}"; Flags: dontcopy' -f $Guard))) { throw "Missing Setup check: $Guard" }
}

# Inspect both role manifests without elevating, installing or changing the firewall.
$Launcher = Join-Path $Root 'dist\coordinator\GPUmates-Coordinator.exe'
if ([Reflection.AssemblyName]::GetAssemblyName($Launcher).Version -ne [version]"$Version.0") {
    throw 'Launcher version mismatch.'
}
foreach ($Role in 'Worker','Coordinator') {
    $Files = @($Source -split '\r?\n' | Where-Object {
        $_ -like 'Source:*' -and ($_ -notmatch 'Check: Is' -or $_ -like "*Check: Is$Role")
    })
    $Required = @('GPUmates.Telemetry.psm1','Uninstall-GPUmatesRole.ps1','Test-RuntimeIntegrity.ps1',
        'gpumates-runtime.json','libomp.dll','LICENSE-LLVM-OpenMP')
    if ($Role -eq 'Worker') {
        $Required += 'GPUmates.Worker.psm1','ggml-rpc-server.exe','Show-WorkerStatus.ps1','Start-WorkerStack.ps1','Start-WorkerFromConfig.ps1','Start-TelemetryFromConfig.ps1'
        if ($Source -notmatch 'Show-WorkerStatus\.ps1"" -Interactive"') { throw 'Worker status shortcut is not interactive.' }
    }
    else {
        $Required += 'GPUmates-Coordinator.exe','llama-server.exe','Start-ModelRouterFromControl.ps1','Start-GPUmatesDashboard.ps1','Start-GPUmatesControlCenter.ps1','Install-Coordinator.ps1','GPUmates.Network.psm1'
    }
    foreach ($Name in $Required) {
        if (-not ($Files | Where-Object { $_.Contains("\$Name`"") })) { throw "$Role setup is missing $Name." }
    }
    if ($Files -match '\\config\\') { throw 'Do not bundle local cluster configuration.' }
    & (Join-Path $PSScriptRoot 'Test-RuntimeIntegrity.ps1') -Role $Role
}
foreach ($Web in 'coordinator','dashboard') {
    $Static = Join-Path $Root "$Web\static"
    $Index = [IO.File]::ReadAllText((Join-Path $Static 'index.html'))
    $Assets = [regex]::Matches($Index, '(?:src|href)="\.?/(assets/[A-Za-z0-9._-]+\.(?:css|js))"')
    if ($Assets.Count -lt 2) { throw "Missing $Web assets in index." }
    foreach ($Asset in $Assets) {
        if (-not (Test-Path -LiteralPath (Join-Path $Static $Asset.Groups[1].Value) -PathType Leaf)) {
            throw "Missing $Web asset: $($Asset.Groups[1].Value)"
        }
    }
}
Write-Host '[PASS] Launcher, both role manifests, interactive shortcut and frontend assets.'

# Exercise the seed-writing part in isolation. No UAC, registry, IP binding or installed data.
$Target = [IO.Path]::GetFullPath((Join-Path ([IO.Path]::GetTempPath()) ('gpumates-seed-' + [Guid]::NewGuid().ToString('N'))))
if ([IO.Path]::GetDirectoryName($Target) -ne [IO.Path]::GetTempPath().TrimEnd('\')) { throw 'Unexpected test location.' }
New-Item -ItemType Directory -Path $Target | Out-Null
try {
    $TrialRuntime = Join-Path $Target 'runtime'
    New-Item -ItemType Directory -Path $TrialRuntime | Out-Null
    Copy-Item -LiteralPath (Join-Path $Root 'runtime\gpumates-runtime.json') -Destination $TrialRuntime
    [IO.File]::WriteAllText((Join-Path $TrialRuntime 'ggml-rpc.dll'), 'tampered fixture')
    $Rejected = $false
    try { & (Join-Path $PSScriptRoot 'Test-RuntimeIntegrity.ps1') -ProjectRoot $Target -Role Worker }
    catch { $Rejected = $_.Exception.Message -like '*integrity check failed for ggml-rpc.dll*' }
    if (-not $Rejected) { throw 'Worker must refuse an altered RPC DLL.' }
    Write-Host '[PASS] Both role integrity checks and rejection of a changed RPC library.'

    $ScriptText = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Install-Coordinator.ps1'))
    $Begin = $ScriptText.IndexOf('$ResolvedInstallRoot = ')
    if ($Begin -lt 0) { throw 'Seed writer was not found.' }
    $SeedWriter = [scriptblock]::Create('param($ScriptDirectory, $RouterPort, $DashboardPort, $ControlPort)' +
        [Environment]::NewLine + $ScriptText.Substring($Begin).Replace('$PSScriptRoot', '$ScriptDirectory'))
    $InstallRoot = $Target
    $NodeName = 'Main PC'
    $CoordinatorAddress = '192.168.1.5'
    & $SeedWriter $PSScriptRoot -RouterPort 18080 -DashboardPort 18090 -ControlPort 18091
    $Nodes = Get-Content -Raw -LiteralPath (Join-Path $Target 'config\telemetry-nodes.json') | ConvertFrom-Json
    if ($Nodes.nodes.Count -ne 1 -or $Nodes.nodes[0].displayIp -ne $CoordinatorAddress -or
        $Nodes.nodes[0].name -ne $NodeName -or $Nodes.dashboard.allowedClientIps.Count -ne 1) {
        throw 'Fresh seed must contain just the local PC.'
    }
    $Library = Join-Path $Target 'config\gpumates-models.ini'
    if ([IO.File]::ReadAllText($Library).Trim() -ne 'version = 1') { throw 'Fresh library must be empty.' }
    $Example = "version = 1`r`n[local]`r`nmodel = X:/unavailable/test.gguf`r`n"
    [IO.File]::WriteAllText($Library, $Example)
    & $SeedWriter $PSScriptRoot
    $Ports = Get-Content -Raw -LiteralPath (Join-Path $Target 'config\network.json') | ConvertFrom-Json
    if ($Ports.routerPort -ne 18080 -or $Ports.dashboardPort -ne 18090 -or $Ports.controlPort -ne 18091) {
        throw 'Upgrade changed configured ports.'
    }
    if ([IO.File]::ReadAllText($Library) -cne $Example) { throw 'Upgrade modified preset content.' }
    Write-Host '[PASS] Clean first install seed and unchanged model library on upgrade.'
}
finally {
    Remove-Item -LiteralPath $Target -Recurse -Force
}
