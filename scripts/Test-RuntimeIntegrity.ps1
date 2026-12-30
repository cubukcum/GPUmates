[CmdletBinding()]
param(
    [ValidateSet('Coordinator','Worker','Release')][string]$Role = 'Release',
    [string]$ProjectRoot
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if (-not $ProjectRoot) { $ProjectRoot = Split-Path -Parent $PSScriptRoot }
$Runtime = Join-Path $ProjectRoot 'runtime'
$Record = Get-Content -LiteralPath (Join-Path $Runtime 'gpumates-runtime.json') -Raw | ConvertFrom-Json
if ($Record.commit -ne '2bbde6cd123cb9e344cb7fe4f58746c7f28a204d' -or
    $Record.modelPatch -ne '4d7bee4f20f2df367ffc5ac235f6551efca44ea8' -or
    $Record.rpcPatch -ne 'ce6625aa3515f0c9ecdf618ee5d09cd7a5c4aae1' -or $Record.coordinatorOnly -isnot [bool] -or
    -not $Record.coordinatorOnly) {
    throw 'Unsupported GPUmates runtime or missing RPC protection. Reinstall the same GPUmates version on all PCs.'
}
$Required = @('ggml-rpc.dll','ggml.dll','ggml-base.dll','ggml-cuda.dll','ggml-cpu-x64.dll',
              'cudart64_13.dll','cublas64_13.dll','cublasLt64_13.dll','libomp.dll')
if ($Role -ne 'Coordinator') { $Required += 'ggml-rpc-server.exe' }
if ($Role -ne 'Worker') {
    $Required += 'llama-server.exe','llama-server-impl.dll','llama-common.dll','llama.dll','mtmd.dll'
    $ChatHash = (Get-FileHash -LiteralPath (Join-Path $ProjectRoot 'chat\static\gpumates-build.json')).Hash
    if ($Record.chatManifest -ne $ChatHash) { throw 'The chat interface and native server were built from different files.' }
}
# Release builds verify every packaged binary. Keep startup checks focused
# on the patched files and their loaders to avoid rehashing the large CUDA libraries.
if ($Role -eq 'Release') {
    $Required += @(Get-ChildItem -LiteralPath $Runtime -File -Force |
        Where-Object Extension -in '.exe','.dll' | ForEach-Object Name)
}
foreach ($Name in ($Required | Select-Object -Unique)) {
    $Path = Join-Path $Runtime $Name
    $Expected = $Record.files.PSObject.Properties[$Name]
    if ($null -eq $Expected -or $Expected.Value -notmatch '^[a-f0-9]{64}$' -or
        -not (Test-Path -LiteralPath $Path -PathType Leaf) -or
        ((Get-Item -LiteralPath $Path -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "Missing or unrecognized runtime component $Name. Run GPUmates Setup again."
    }
    if ($Role -ne 'Release' -and $Name -match '^(cublas|cudart|ggml-cuda)') { continue }
    if ((Get-FileHash -LiteralPath $Path).Hash -ne $Expected.Value) { throw "Runtime integrity check failed for $Name." }
}
$Rpc = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes((Join-Path $Runtime 'ggml-rpc.dll')))
if (-not $Rpc.Contains('GPUMATES_RPC_COORDINATOR') -or -not $Rpc.Contains('smaller than type size')) {
    throw 'The installed RPC library lacks the required GPUmates patches.'
}
if ($Role -eq 'Release') { Write-Host '[PASS] Native release files, RPC backport, coordinator restriction and matching chat manifest.' }
