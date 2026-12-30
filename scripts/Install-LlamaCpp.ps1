[CmdletBinding()]
param(
    [string]$ProjectRoot,
    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($ProjectRoot)) {
    $ProjectRoot = Split-Path -Parent $PSScriptRoot
}

$ProjectRoot = (Get-Item -LiteralPath $ProjectRoot -ErrorAction Stop).FullName
$DownloadRoot = Join-Path $ProjectRoot 'downloads'
$RuntimeRoot = Join-Path $ProjectRoot 'runtime'
$ReleaseBase = 'https://github.com/ggml-org/llama.cpp/releases/download/b13810'

function Get-LlamaRuntimeVersion([string]$Directory) {
    # Windows PowerShell 5.1 treats version information on stderr as errors.
    $ErrorActionPreference = 'Continue'
    $Lines = & (Join-Path $Directory 'llama-server.exe') --version 2>&1
    $VersionText = $Lines -join "`n"
    if ($LASTEXITCODE -ne 0 -or $VersionText -notmatch 'build 13810, commit 2bbde6cd1') {
        throw "llama-server validation failed: $VersionText"
    }
    $VersionText
}

$Assets = @(
    [pscustomobject]@{
        Name = 'llama-b13810-bin-win-cuda-13.5-x64.zip'
        Uri = "$ReleaseBase/llama-b13810-bin-win-cuda-13.5-x64.zip"
        Sha256 = '2a3cc52466584f68a44306c59bdb2bafd0f6af91611ba20de95c5ce8e1aa39d8'
    },
    [pscustomobject]@{
        Name = 'cudart-llama-bin-win-cuda-13.5-x64.zip'
        Uri = "$ReleaseBase/cudart-llama-bin-win-cuda-13.5-x64.zip"
        Sha256 = 'c2bf4cc202bfbaaa7a0b75f5082457c3811326947bb216059b72839d844e9cba'
    }
)

$RequiredFiles = @(
    'llama-server.exe',
    'llama-server-impl.dll',
    'llama-bench.exe',
    'llama-bench-impl.dll',
    'llama-common.dll',
    'llama.dll',
    'mtmd.dll',
    'ggml-rpc-server.exe',
    'ggml.dll',
    'ggml-base.dll',
    'ggml-cpu-x64.dll',
    'ggml-cuda.dll',
    'ggml-rpc.dll',
    'libomp.dll',
    'LICENSE-LLVM-OpenMP',
    'cudart64_13.dll',
    'cublas64_13.dll',
    'cublasLt64_13.dll'
)

foreach ($Folder in @($DownloadRoot, $RuntimeRoot)) {
    if (Test-Path -LiteralPath $Folder) {
        $Item = Get-Item -LiteralPath $Folder -Force
        if (-not $Item.PSIsContainer -or ($Item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Expected a regular project directory: $Folder"
        }
    }
}
New-Item -ItemType Directory -Force -Path $DownloadRoot | Out-Null

foreach ($Asset in $Assets) {
    $ArchivePath = Join-Path $DownloadRoot $Asset.Name

    if (Test-Path -LiteralPath $ArchivePath) {
        $CurrentHash = (Get-FileHash -LiteralPath $ArchivePath -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($CurrentHash -ne $Asset.Sha256) {
            if (-not $Force) {
                throw "Hash mismatch for $ArchivePath. Re-run with -Force to preserve it as .invalid and download a clean copy."
            }

            $Timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
            Move-Item -LiteralPath $ArchivePath -Destination "$ArchivePath.invalid-$Timestamp"
        }
    }

    if (-not (Test-Path -LiteralPath $ArchivePath)) {
        Write-Host "Downloading $($Asset.Name)..."
        $PartialPath = "$ArchivePath.$([guid]::NewGuid().ToString('N')).partial"
        Invoke-WebRequest -Uri $Asset.Uri -OutFile $PartialPath -UseBasicParsing
        if ((Get-FileHash -LiteralPath $PartialPath -Algorithm SHA256).Hash -ne $Asset.Sha256) {
            throw "Downloaded hash mismatch for $($Asset.Name). The unverified file remains at $PartialPath."
        }
        Move-Item -LiteralPath $PartialPath -Destination $ArchivePath
    }
}

$StagingRoot = Join-Path $ProjectRoot ('.runtime-staging-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $StagingRoot | Out-Null

try {
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem

    foreach ($Asset in $Assets) {
        $ArchivePath = Join-Path $DownloadRoot $Asset.Name
        # Keep the verified file open read-only throughout extraction.
        $Stream = [IO.File]::OpenRead($ArchivePath)
        $Archive = $null

        try {
            if ((Get-FileHash -InputStream $Stream -Algorithm SHA256).Hash -ne $Asset.Sha256) {
                throw "Archive changed before extraction: $ArchivePath"
            }
            $Stream.Position = 0
            $Archive = [IO.Compression.ZipArchive]::new($Stream, [IO.Compression.ZipArchiveMode]::Read)
            foreach ($Entry in $Archive.Entries) {
                $LeafName = [System.IO.Path]::GetFileName($Entry.FullName)
                if ([string]::IsNullOrWhiteSpace($LeafName)) {
                    continue
                }

                if ($LeafName -notin $RequiredFiles -and $LeafName -notlike 'ggml-cpu-*.dll') {
                    continue
                }

                $DestinationPath = Join-Path $StagingRoot $LeafName
                [System.IO.Compression.ZipFileExtensions]::ExtractToFile(
                    $Entry,
                    $DestinationPath,
                    $false
                )
            }
        }
        finally {
            if ($null -ne $Archive) { $Archive.Dispose() }
            $Stream.Dispose()
        }
    }

    foreach ($RequiredFile in $RequiredFiles) {
        if (-not (Test-Path -LiteralPath (Join-Path $StagingRoot $RequiredFile))) {
            throw "The release archives did not contain required file: $RequiredFile"
        }
    }

    [void](Get-LlamaRuntimeVersion $StagingRoot)

    # Replace the directory as a unit to keep obsolete DLLs out of the release.
    # Retain the previous runtime outside the packaging path for rollback.
    $BackupRoot = Join-Path $DownloadRoot ('runtime-backup-' + [guid]::NewGuid().ToString('N'))
    if (Test-Path -LiteralPath $RuntimeRoot) {
        [IO.Directory]::Move($RuntimeRoot, $BackupRoot)
        Write-Host "Saved previous runtime at $BackupRoot"
    }
    $Promoted = $false
    try {
        [IO.Directory]::Move($StagingRoot, $RuntimeRoot)
        $Promoted = $true
        & (Join-Path $PSScriptRoot 'Build-PatchedRpc.ps1') -ProjectRoot $ProjectRoot
        & (Join-Path $PSScriptRoot 'Test-RuntimeIntegrity.ps1') -Role Release -ProjectRoot $ProjectRoot
        $VersionOutput = Get-LlamaRuntimeVersion $RuntimeRoot
    }
    catch {
        if ($Promoted -and (Test-Path -LiteralPath $RuntimeRoot)) {
            $RejectedRoot = Join-Path $DownloadRoot ('runtime-rejected-' + [guid]::NewGuid().ToString('N'))
            [IO.Directory]::Move($RuntimeRoot, $RejectedRoot)
            Write-Warning "Unpatched runtime set aside at $RejectedRoot"
        }
        if ((Test-Path -LiteralPath $BackupRoot) -and -not (Test-Path -LiteralPath $RuntimeRoot)) {
            [IO.Directory]::Move($BackupRoot, $RuntimeRoot)
        }
        throw
    }
}
finally {
    if ((Test-Path -LiteralPath $StagingRoot) -and
        [IO.Path]::GetDirectoryName($StagingRoot) -eq $ProjectRoot -and
        [IO.Path]::GetFileName($StagingRoot) -match '^\.runtime-staging-[a-f0-9]{32}$' -and
        -not ((Get-Item -LiteralPath $StagingRoot -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        Remove-Item -LiteralPath $StagingRoot -Recurse -Force
    }
}

Write-Host $VersionOutput
Write-Host "Installed and verified llama.cpp b13810 at $RuntimeRoot"
