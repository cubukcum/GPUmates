# Rebuild the server and RPC together. The stock server embeds an older UI
# and recognizes only its own compiled asset names on API-key protected LANs.
[CmdletBinding()]
param([string]$ProjectRoot)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if (-not $ProjectRoot) { $ProjectRoot = Split-Path -Parent $PSScriptRoot }
$ProjectRoot = (Resolve-Path -LiteralPath $ProjectRoot).Path
$Runtime = Join-Path $ProjectRoot 'runtime'
$Commit = '2bbde6cd123cb9e344cb7fe4f58746c7f28a204d'
$Archive = Join-Path $ProjectRoot 'downloads\llama-b13810-source.tar.gz'
$Static = Join-Path $ProjectRoot 'chat\static'
$ManifestPath = Join-Path $Static 'gpumates-build.json'
& (Join-Path $ProjectRoot 'chat\Test-ChatUiBuild.ps1')
$Manifest = Get-Content -Raw -LiteralPath $ManifestPath | ConvertFrom-Json
if ($Manifest.llamaBuild -ne 13810 -or $Manifest.llamaCommit -notmatch '^2bbde6cd1') {
    throw 'Build the pinned b13810 chat UI before building the native runtime.'
}

function Confirm-FileDigest([string]$Path, [string]$Digest) {
    if ((Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash -ne $Digest) {
        throw "Unexpected SHA-256 for $Path. Refusing to build."
    }
}
if (-not (Test-Path -LiteralPath $Archive)) {
    Invoke-WebRequest -UseBasicParsing -Uri "https://codeload.github.com/ggml-org/llama.cpp/tar.gz/$Commit" -OutFile $Archive
}
Confirm-FileDigest $Archive '67155D7DD33FA9FA7869B7205A89FB3935D10A3497D2A996890DBD1A9EB7A773'
$Patch = Join-Path $PSScriptRoot 'ggml-rpc-35110.patch'
$PeerPatch = Join-Path $PSScriptRoot 'ggml-rpc-coordinator.patch'
$ModelPatch = Join-Path $PSScriptRoot 'llama-model-loader.patch'
# Production change from ggml-org/llama.cpp#34572 @ 4d7bee4f20f2df367ffc5ac235f6551efca44ea8.
Confirm-FileDigest $ModelPatch 'B7770BCF9C998E8944C39EEA9861B72991B1FE8BA0A4CA06DD69274EF6349BDB'
# Only the implementation from ggml-org/llama.cpp#35110 @ ce6625aa3515f0c9ecdf618ee5d09cd7a5c4aae1.
Confirm-FileDigest $Patch '83C6F8B749E7302E8AC5325F4E8C5FDD74F262BADEE09471A46AC1AC097E785A'
Confirm-FileDigest $PeerPatch 'FD7119A60EB113B897765A745DE8580A0B526F61FB44958F6AF53ABF84ACB23F'
$CMake = Get-Command cmake.exe -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty Source
if (-not $CMake) {
    $CMake = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\2022\BuildTools\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe'
}
if (-not (Test-Path -LiteralPath $CMake)) { throw 'Install Visual Studio 2022 C++ Build Tools with CMake and the Windows SDK.' }
$Stage = Join-Path $ProjectRoot ('results\native-' + [guid]::NewGuid().ToString('N').Substring(0,10))
$Src = Join-Path $Stage 'src'
$Build = Join-Path $Stage 'out'
New-Item -ItemType Directory -Path $Src -Force | Out-Null
& tar.exe -xzf $Archive -C $Src --strip-components 1
if ($LASTEXITCODE -ne 0) { throw 'Could not extract the pinned source tree.' }
$OldCeiling = $env:GIT_CEILING_DIRECTORIES
Push-Location -LiteralPath $Src
try {
    $env:GIT_CEILING_DIRECTORIES = $Stage
    & git.exe apply --no-index $Patch $PeerPatch $ModelPatch
    if ($LASTEXITCODE -ne 0) { throw 'The runtime patches did not apply cleanly.' }
    Confirm-FileDigest 'src\llama-model-loader.cpp' 'D46C7C13495A83D2EE33B9ADBC80AF24C343381FC52890C76232E2D310EA6A4C'
    Confirm-FileDigest 'ggml\src\ggml-rpc\ggml-rpc.cpp' '698BA4E24AA39877EF7654380EE709E669577A95B72BC9658D79E35653E5A03D'
    Confirm-FileDigest 'ggml\src\ggml-rpc\transport.cpp' '40E9A44A6E130CC29ECDD6C086B81FB2A7C862376D0C1EC23B8DB306520C9ED1'
    $Dist = Join-Path $Src 'ui\apps\chat\dist'
    if (Test-Path -LiteralPath $Dist) { throw 'Unexpected prebuilt UI in source tree.' }
    Copy-Item -LiteralPath $Static -Destination $Dist -Recurse
    $ManifestHash = (Get-FileHash -LiteralPath (Join-Path $Dist 'gpumates-build.json')).Hash
    # The exact-release CPU and CUDA plugins load dynamically, so building
    # the patched targets needs neither a CUDA compiler nor an NVIDIA GPU.
    & $CMake -S $Src -B $Build -G 'Visual Studio 17 2022' -A x64 `
        -DLLAMA_BUILD_NUMBER=13810 -DLLAMA_BUILD_COMMIT=2bbde6cd1 -DLLAMA_USE_PREBUILT_UI=OFF `
        -DLLAMA_BUILD_UI=OFF -DLLAMA_OPENSSL=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF `
        -DLLAMA_BUILD_SERVER=ON -DGGML_RPC=ON -DGGML_BACKEND_DL=ON -DGGML_NATIVE=OFF `
        -DGGML_CPU=OFF -DGGML_OPENMP=OFF -DBUILD_SHARED_LIBS=ON '-DCMAKE_CXX_FLAGS=/EHsc /MP8 /bigobj'
    if ($LASTEXITCODE -ne 0) { throw 'Native configuration failed.' }
    & $CMake --build $Build --config Release --target llama-server ggml-rpc-server --parallel 1
    if ($LASTEXITCODE -ne 0) { throw 'Native compilation failed.' }
    Confirm-FileDigest $ManifestPath $ManifestHash
    foreach ($File in 'ggml-rpc.dll','ggml-rpc-server.exe','ggml.dll','ggml-base.dll','llama.dll','llama-common.dll','mtmd.dll','llama-server.exe','llama-server-impl.dll') {
        Copy-Item -LiteralPath (Join-Path $Build "bin\Release\$File") -Destination $Runtime -Force
    }
    $Hashes = [ordered]@{}
    Get-ChildItem -LiteralPath $Runtime -File | Where-Object Extension -in '.exe','.dll' | ForEach-Object {
        $Hashes[$_.Name] = (Get-FileHash -LiteralPath $_.FullName).Hash
    }
    [ordered]@{
        commit = $Commit
        rpcPatch = 'ce6625aa3515f0c9ecdf618ee5d09cd7a5c4aae1'
        modelPatch = '4d7bee4f20f2df367ffc5ac235f6551efca44ea8'
        coordinatorOnly = $true
        chatManifest = $ManifestHash
        files = $Hashes
    } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $Runtime 'gpumates-runtime.json') -Encoding ASCII
    Write-Host "Built b13810 with the RPC backport, coordinator restriction and audited UI. Build directory: $Stage"
}
finally {
    Pop-Location
    $env:GIT_CEILING_DIRECTORIES = $OldCeiling
}
