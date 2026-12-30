[CmdletBinding()]
param([string]$ChatRoot, [string]$StaticRoot)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($ChatRoot)) { $ChatRoot = $PSScriptRoot }
$RebuildHint = 'Run chat\Build-ChatUi.ps1 before building the installer.'
$ResolvedChatRoot = (Resolve-Path -LiteralPath $ChatRoot -ErrorAction Stop).Path
if (-not $StaticRoot) { $StaticRoot = Join-Path $ResolvedChatRoot 'static' }
$StaticRoot = (Resolve-Path -LiteralPath $StaticRoot -ErrorAction Stop).Path
$ManifestPath = Join-Path $StaticRoot 'gpumates-build.json'
if (-not (Test-Path -LiteralPath $ManifestPath -PathType Leaf)) {
    throw "The GPUmates chat build manifest is missing. $RebuildHint"
}
try {
    $Manifest = Get-Content -LiteralPath $ManifestPath -Raw | ConvertFrom-Json -ErrorAction Stop
    if ($Manifest.schemaVersion -ne 2 -or $Manifest.llamaBuild -ne 13810 -or
        $Manifest.llamaCommit -ne '2bbde6cd123cb9e344cb7fe4f58746c7f28a204d' -or
        $Manifest.sourceSha256 -ne '67155D7DD33FA9FA7869B7205A89FB3935D10A3497D2A996890DBD1A9EB7A773' -or
        $null -eq $Manifest.sources -or $null -eq $Manifest.files) {
        throw 'Unsupported manifest schema.'
    }
}
catch { throw "The GPUmates chat build manifest is invalid. $RebuildHint" }

function Assert-BuildHash {
    param([string]$Path, [string]$ExpectedHash, [string]$Label)
    if ($ExpectedHash -notmatch '^[a-fA-F0-9]{64}$' -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "The GPUmates chat build is incomplete: $Label. $RebuildHint"
    }
    $ActualHash = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
    if ($ActualHash -ne $ExpectedHash) {
        throw "The GPUmates chat build is stale or changed: $Label. $RebuildHint"
    }
}

$SourceNames = @('gpu-bar.js', 'gpu-bar.css', 'Build-ChatUi.ps1', 'Prepare-ChatSource.mjs', 'package.json', 'package-lock.json', 'THIRD-PARTY-NOTICES.txt')
foreach ($SourceName in $SourceNames) {
    $SourceProperty = $Manifest.sources.PSObject.Properties[$SourceName]
    if ($null -eq $SourceProperty) { throw "Missing chat source hash: $SourceName. $RebuildHint" }
    Assert-BuildHash -Path (Join-Path $ResolvedChatRoot $SourceName) -ExpectedHash ([string]$SourceProperty.Value) -Label $SourceName
}

$StaticPrefix = [IO.Path]::GetFullPath($StaticRoot).TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
$ManifestFiles = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
foreach ($Entry in @($Manifest.files)) {
    $RelativePath = [string]$Entry.path
    if ($RelativePath -notmatch '^[A-Za-z0-9_][A-Za-z0-9_./-]*$' -or
        @($RelativePath.Split('/') | Where-Object { $_ -in @('', '.', '..') }).Count -gt 0 -or
        -not $ManifestFiles.Add($RelativePath)) {
        throw "The GPUmates chat manifest contains an invalid or repeated asset path. $RebuildHint"
    }
    $AssetPath = [IO.Path]::GetFullPath((Join-Path $StaticRoot $RelativePath))
    if (-not $AssetPath.StartsWith($StaticPrefix, [StringComparison]::OrdinalIgnoreCase)) {
        throw "A GPUmates chat asset resolves outside the bundle. $RebuildHint"
    }
    Assert-BuildHash -Path $AssetPath -ExpectedHash ([string]$Entry.sha256) -Label $RelativePath
}
foreach ($RequiredAsset in @('index.html', 'sw.js', 'service-worker.js', 'build.json', '_app/version.json', 'manifest.webmanifest')) {
    if (-not $ManifestFiles.Contains($RequiredAsset)) { throw "The chat manifest is missing $RequiredAsset. $RebuildHint" }
}
foreach ($Asset in Get-ChildItem -LiteralPath $StaticRoot -Recurse -Force) {
    if (($Asset.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw "Chat assets cannot contain symbolic links or junctions. $RebuildHint"
    }
    if ($Asset.PSIsContainer) { continue }
    $RelativePath = $Asset.FullName.Substring($StaticPrefix.Length).Replace('\', '/')
    if ($RelativePath -ne 'gpumates-build.json' -and -not $ManifestFiles.Contains($RelativePath)) {
        throw "Untracked asset in GPUmates chat bundle: $RelativePath. $RebuildHint"
    }
}
foreach ($Name in @('sw.js', 'service-worker.js')) {
    if (-not [IO.File]::ReadAllText((Join-Path $StaticRoot $Name)).Contains('__GPUMATES_INDEX_REVISION__')) {
        throw "Missing cache revision marker in $Name. $RebuildHint"
    }
}
$Index = [IO.File]::ReadAllText((Join-Path $StaticRoot 'index.html'))
if (-not $Index.Contains('__GPUMATES_DASHBOARD_URL__') -or -not $Index.Contains('gpumates-gpu-bar-styles')) {
    throw "The chat index is missing the GPU widget. $RebuildHint"
}
$Package = Get-Content -LiteralPath (Join-Path $ResolvedChatRoot 'package.json') -Raw | ConvertFrom-Json
$Purifier = [string]$Package.devDependencies.dompurify
if ($Purifier -notmatch '^\d+\.\d+\.\d+$' -or [version]$Purifier -lt [version]'3.5.0') {
    throw 'Pin DOMPurify to a supported version.'
}
$FoundPurifier = $false
foreach ($Name in $ManifestFiles) {
    if ($Name -notlike '_app/*.js') { continue }
    $Code = [IO.File]::ReadAllText((Join-Path $StaticRoot $Name))
    if ($Code.Contains('DOMPurify') -and $Code.Contains('.version=`' + $Purifier + '`')) { $FoundPurifier = $true }
}
if (-not $FoundPurifier) { throw "Could not verify DOMPurify $Purifier in the compiled assets. $RebuildHint" }
Write-Host "GPUmates chat verified with DOMPurify $Purifier, $($SourceNames.Count) source hashes and $($ManifestFiles.Count) asset hashes."
