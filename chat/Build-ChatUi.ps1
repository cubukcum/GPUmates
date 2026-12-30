[CmdletBinding()]
param([string]$SourceArchive)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$Build = 13810
$Commit = '2bbde6cd123cb9e344cb7fe4f58746c7f28a204d'
$SourceSha256 = '67155D7DD33FA9FA7869B7205A89FB3935D10A3497D2A996890DBD1A9EB7A773'
$OutputRoot = Join-Path $PSScriptRoot 'static'
$BuildRoot = Join-Path $ProjectRoot ('results\chat-build-' + [Guid]::NewGuid().ToString('N').Substring(0, 10))
$ChatApp = Join-Path $BuildRoot 'ui\apps\chat'
$StagingRoot = Join-Path $ChatApp 'dist'
$Utf8 = [Text.UTF8Encoding]::new($false)
New-Item -ItemType Directory -Path $BuildRoot | Out-Null

# Server builds can contain older browser libraries. Rebuild from the pinned
# sources with the reviewed lockfile, including all compiled devDependencies.
if (-not $SourceArchive) {
    $SourceArchive = Join-Path $BuildRoot 'source.tar.gz'
    Invoke-WebRequest -UseBasicParsing -Uri "https://codeload.github.com/ggml-org/llama.cpp/tar.gz/$Commit" -OutFile $SourceArchive
}
if ((Get-FileHash -LiteralPath $SourceArchive -Algorithm SHA256).Hash -ne $SourceSha256) {
    throw "Unexpected llama.cpp b$Build source archive. Review the upstream source before rebuilding."
}
tar.exe -xzf $SourceArchive -C $BuildRoot --strip-components 1 "llama.cpp-$Commit/ui"
if ($LASTEXITCODE) { throw 'Could not extract the pinned chat sources.' }

$Sources = [ordered]@{}
foreach ($Name in @('gpu-bar.js', 'gpu-bar.css', 'Build-ChatUi.ps1', 'Prepare-ChatSource.mjs', 'package.json', 'package-lock.json', 'THIRD-PARTY-NOTICES.txt')) {
    $Path = Join-Path $PSScriptRoot $Name
    $Sources[$Name] = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($Name -in @('package.json', 'package-lock.json')) { Copy-Item -LiteralPath $Path -Destination $ChatApp -Force }
}

$PriorBuild = $env:LLAMA_BUILD_NUMBER
$PriorOutput = $env:LLAMA_UI_OUT_DIR
$PriorSharing = $env:VITE_PUBLIC_HUGGING_FACE
Push-Location -LiteralPath $ChatApp
try {
    $env:LLAMA_BUILD_NUMBER = "b$Build"
    $env:LLAMA_UI_OUT_DIR = $null
    $env:VITE_PUBLIC_HUGGING_FACE = 'false'
    node (Join-Path $PSScriptRoot 'Prepare-ChatSource.mjs')
    if ($LASTEXITCODE) { throw 'Could not prepare the chat production build.' }
    npm.cmd audit --include=dev --package-lock-only --ignore-scripts --audit-level=low
    if ($LASTEXITCODE) { throw 'Chat dependency audit failed. Resolve any findings before building.' }
    npm.cmd ci --include=dev --ignore-scripts --no-fund --no-audit --prefer-offline
    if ($LASTEXITCODE) { throw 'Could not install the locked chat dependencies.' }
    npm.cmd run build
    if ($LASTEXITCODE) { throw 'Chat UI compilation failed.' }
}
finally {
    Pop-Location
    $env:LLAMA_BUILD_NUMBER = $PriorBuild
    $env:LLAMA_UI_OUT_DIR = $PriorOutput
    $env:VITE_PUBLIC_HUGGING_FACE = $PriorSharing
}

# The native desktop title bar and phone safe area already reserve space for
# controls. Extend these insets so that the widget does not cover navigation.
$LayoutCss = @'
:root { --safe-area-top: calc(env(safe-area-inset-top, 0px) + 44px) !important; }
gpumates-gpu-bar { top: max(env(safe-area-inset-top, 0px), env(titlebar-area-height, 0px)); }
@media (min-width: 768px) {
  :root { --titlebar-area-height: calc(env(titlebar-area-height, 0px) + 44px) !important; }
  aside[style*="--sidebar-top"] { --sidebar-top: calc(var(--titlebar-area-height) + 0.25rem) !important; }
  nav[aria-label="Open conversations"] { top: var(--titlebar-area-height) !important; margin-top: 0 !important; }
}
'@
$WidgetJs = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'gpu-bar.js'))
$WidgetCss = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'gpu-bar.css'))
$IndexPath = Join-Path $StagingRoot 'index.html'
$Index = [IO.File]::ReadAllText($IndexPath)
if (-not $Index.Contains('</head>') -or -not $Index.Contains('</body>')) { throw 'Review the upstream chat layout.' }
$HeadAddition = '<meta name="gpumates-dashboard-url" content="__GPUMATES_DASHBOARD_URL__">' + "`n<style>$LayoutCss</style>`n"
$BodyAddition = '<template id="gpumates-gpu-bar-styles"><style>' + $WidgetCss + '</style></template>' + "`n<script>" + $WidgetJs + "</script>`n"
$Index = $Index.Replace('</head>', $HeadAddition + '</head>').Replace('</body>', $BodyAddition + '</body>')
[IO.File]::WriteAllText($IndexPath, $Index, $Utf8)
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'THIRD-PARTY-NOTICES.txt') -Destination $StagingRoot
$Files = @(Get-ChildItem -LiteralPath $StagingRoot -Recurse -File | Sort-Object FullName | ForEach-Object {
    [ordered]@{ path = $_.FullName.Substring($StagingRoot.Length + 1).Replace('\', '/'); sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant() }
})
$Manifest = [ordered]@{
    schemaVersion = 2
    llamaBuild = $Build
    llamaCommit = $Commit
    sourceSha256 = $SourceSha256.ToLowerInvariant()
    sources = $Sources
    files = $Files
}
[IO.File]::WriteAllText((Join-Path $StagingRoot 'gpumates-build.json'), ($Manifest | ConvertTo-Json -Depth 5), $Utf8)

# Verify a complete staged snapshot before replacing the published files.
# Keep the previous bundle for diagnostics, outside the installer input.
$Snapshot = Join-Path $BuildRoot 'static'
Move-Item -LiteralPath $StagingRoot -Destination $Snapshot
& (Join-Path $PSScriptRoot 'Test-ChatUiBuild.ps1') -StaticRoot $Snapshot
$Previous = Join-Path $BuildRoot 'previous'
if (Test-Path -LiteralPath $OutputRoot) {
    $Existing = Get-Item -LiteralPath $OutputRoot -Force
    if ($Existing.FullName -ne $OutputRoot -or ($Existing.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'The chat output must be an ordinary directory.'
    }
    Move-Item -LiteralPath $OutputRoot -Destination $Previous
}
try { Move-Item -LiteralPath $Snapshot -Destination $OutputRoot }
catch {
    if (Test-Path -LiteralPath $Previous) { Move-Item -LiteralPath $Previous -Destination $OutputRoot }
    throw
}
Write-Host "Built GPUmates chat UI ($($Files.Count) files) in $OutputRoot"
