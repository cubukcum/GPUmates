[CmdletBinding()]
param([string]$CompilerPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ProjectRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$LauncherBuild = Join-Path $ProjectRoot 'installer\coordinator\Build-CoordinatorLauncher.ps1'
$InstallerSource = Join-Path $PSScriptRoot 'GPUmatesUnified.iss'
$StaticIndex = Join-Path $ProjectRoot 'coordinator\static\index.html'
$ControlSources = @(
    (Get-ChildItem -LiteralPath (Join-Path $ProjectRoot 'dashboard\control') -Recurse -File | ForEach-Object FullName)
    (Join-Path $ProjectRoot 'dashboard\vite.control.config.ts')
)
& (Join-Path $ProjectRoot 'scripts\Test-ReleaseSecurity.ps1')

& $LauncherBuild
if ($LASTEXITCODE -ne 0) { throw "Coordinator launcher build failed with exit code $LASTEXITCODE." }
if (-not (Test-Path -LiteralPath $StaticIndex -PathType Leaf)) {
    throw 'The Control Center web build is missing. Run pnpm run build:control in dashboard first.'
}
$StaticBuildTime = (Get-Item -LiteralPath $StaticIndex).LastWriteTimeUtc
$NewerSources = @($ControlSources | Where-Object {
        -not (Test-Path -LiteralPath $_ -PathType Leaf) -or (Get-Item -LiteralPath $_).LastWriteTimeUtc -gt $StaticBuildTime
    })
if ($NewerSources.Count -gt 0) {
    throw "The Control Center web build is stale. Run pnpm run build:control first. Newer or missing source: $($NewerSources -join ', ')"
}
$IndexText = Get-Content -LiteralPath $StaticIndex -Raw
if ($IndexText -match '__GPUMATES_CONTROL_TOKEN__|gpumates-control-token') {
    throw 'The Control Center index contains the legacy unauthenticated token placeholder.'
}

$CompilerCandidates = @(
    (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe'),
    (Join-Path $env:USERPROFILE 'AppData\Local\Programs\Inno Setup 6\ISCC.exe'),
    (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe'),
    (Join-Path $env:ProgramFiles 'Inno Setup 6\ISCC.exe')
)
if ([string]::IsNullOrWhiteSpace($CompilerPath)) {
    $Compiler = $CompilerCandidates | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
    if ([string]::IsNullOrWhiteSpace($Compiler)) { throw 'Inno Setup 6 command-line compiler (ISCC.exe) was not found. Pass -CompilerPath for a portable compiler.' }
}
else {
    $Compiler = (Resolve-Path -LiteralPath $CompilerPath -ErrorAction Stop).Path
    if (-not (Test-Path -LiteralPath $Compiler -PathType Leaf)) { throw 'CompilerPath must point to ISCC.exe.' }
}

# Use only disposable installations, listeners and processes to test updates.
& (Join-Path $ProjectRoot 'scripts\Test-RoleChangeSafety.ps1')
& (Join-Path $ProjectRoot 'scripts\Test-CoordinatorIdentity.ps1')
& (Join-Path $ProjectRoot 'scripts\Test-ControlCenterExit.ps1')
& (Join-Path $ProjectRoot 'scripts\Test-UpdateShutdown.ps1')
& (Join-Path $ProjectRoot 'scripts\Test-SetupChoices.ps1') -CompilerPath $Compiler

$VersionMatch = Select-String -LiteralPath $InstallerSource -Pattern '^#define\s+AppVersion\s+"([^"]+)"$' | Select-Object -First 1
if ($null -eq $VersionMatch) { throw 'Could not read AppVersion from GPUmatesUnified.iss.' }
$AppVersion = $VersionMatch.Matches[0].Groups[1].Value

& $Compiler $InstallerSource
if ($LASTEXITCODE -ne 0) { throw "Inno Setup compilation failed with exit code $LASTEXITCODE." }

$OutputPath = Join-Path $ProjectRoot ("dist\installer\GPUmates-Setup-{0}.exe" -f $AppVersion)
$Hash = Get-FileHash -LiteralPath $OutputPath -Algorithm SHA256
$ChecksumPath = "$OutputPath.sha256"
('{0}  {1}' -f $Hash.Hash, (Split-Path -Leaf $OutputPath)) | Set-Content -LiteralPath $ChecksumPath -Encoding ASCII

Write-Host "Built: $OutputPath"
Write-Host "SHA256: $($Hash.Hash)"
