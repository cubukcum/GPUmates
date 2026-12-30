[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$DashboardBaseUrl,
    [ValidateRange(1024, 65535)][int]$DashboardPort = 8090,
    [string]$TemplateRoot,
    [string]$OutputRoot
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not $PSBoundParameters.ContainsKey('DashboardPort')) {
    Import-Module (Join-Path $PSScriptRoot 'GPUmates.Network.psm1') -Force
    $NetworkConfiguration = Get-GPUmatesNetworkConfiguration -ProjectRoot (Split-Path -Parent $PSScriptRoot)
    $DashboardPort = $NetworkConfiguration.dashboardPort
}

# Accept only the selected dashboard listener, never arbitrary external content.
$UrlText = $DashboardBaseUrl.Trim()
if ($UrlText -notmatch ('^http://(localhost|(?:0|[1-9][0-9]{0,2})(?:\.(?:0|[1-9][0-9]{0,2})){3}):' + $DashboardPort + '/?$')) {
    throw "DashboardBaseUrl must use localhost or an exact private/loopback IPv4 address on configured HTTP port $DashboardPort."
}
$DashboardUri = [uri]$UrlText
if ($DashboardUri.Host -ne 'localhost') {
    $Address = $null
    if (-not [Net.IPAddress]::TryParse($DashboardUri.Host, [ref]$Address) -or
        $Address.AddressFamily -ne [Net.Sockets.AddressFamily]::InterNetwork) {
        throw 'DashboardBaseUrl must contain a valid IPv4 address.'
    }
    $Octets = $Address.GetAddressBytes()
    $PrivateOrLoopback = $Octets[0] -eq 10 -or $Octets[0] -eq 127 -or
        ($Octets[0] -eq 172 -and $Octets[1] -ge 16 -and $Octets[1] -le 31) -or
        ($Octets[0] -eq 192 -and $Octets[1] -eq 168)
    if (-not $PrivateOrLoopback) { throw 'DashboardBaseUrl must use a private or loopback IPv4 address.' }
}
$NormalizedDashboardUrl = $DashboardUri.GetLeftPart([UriPartial]::Authority)

# Check the full path, including parents, before reading or writing each asset.
# Direct filesystem calls avoid thousands of provider lookups on a split UI.
function Assert-OrdinaryPath {
    param([Parameter(Mandatory)][string]$Path)
    $CurrentPath = $Path
    while ($CurrentPath) {
        try {
            if ([IO.File]::GetAttributes($CurrentPath) -band [IO.FileAttributes]::ReparsePoint) {
                throw "Chat UI paths cannot use a symbolic link or junction: $CurrentPath"
            }
        }
        catch [IO.FileNotFoundException], [IO.DirectoryNotFoundException] {
            # A new destination may not exist yet. Still check each parent.
        }
        $CurrentPath = [IO.Path]::GetDirectoryName($CurrentPath)
    }
}

if ([string]::IsNullOrWhiteSpace($TemplateRoot)) {
    $TemplateRoot = Join-Path (Split-Path -Parent $PSScriptRoot) 'chat\static'
}
$SourceRoot = (Resolve-Path -LiteralPath $TemplateRoot -ErrorAction Stop).Path.TrimEnd('\', '/')
$ManifestPath = Join-Path $SourceRoot 'gpumates-build.json'
Assert-OrdinaryPath -Path $ManifestPath
$Build = Get-Content -LiteralPath $ManifestPath -Raw | ConvertFrom-Json
if ($Build.schemaVersion -ne 2 -or @($Build.files).Count -lt 1) {
    throw 'The installed chat manifest is invalid. Run GPUmates Setup again.'
}
# A new directory per manifest keeps assets left by older installations out of the web root.
if ([string]::IsNullOrWhiteSpace($OutputRoot)) {
    $Revision = (Get-FileHash -LiteralPath $ManifestPath).Hash.Substring(0,16)
    $OutputRoot = Join-Path $env:LOCALAPPDATA "GPUmates\Coordinator\ChatUi-$Revision"
}
$DestinationRoot = [IO.Path]::GetFullPath($OutputRoot).TrimEnd('\', '/')
$SourcePrefix = $SourceRoot + [IO.Path]::DirectorySeparatorChar
$DestinationPrefix = $DestinationRoot + [IO.Path]::DirectorySeparatorChar
if ($DestinationRoot -eq [IO.Path]::GetPathRoot($DestinationRoot).TrimEnd('\', '/') -or
    $DestinationRoot.Equals($SourceRoot, [StringComparison]::OrdinalIgnoreCase) -or
    $DestinationPrefix.StartsWith($SourcePrefix, [StringComparison]::OrdinalIgnoreCase) -or
    $SourcePrefix.StartsWith($DestinationPrefix, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Chat UI output must be a separate dedicated directory, outside the template directory.'
}

Assert-OrdinaryPath -Path $DestinationRoot
$Files = @{}
foreach ($Entry in $Build.files) {
    $Path = [string]$Entry.path
    if ($Path -notmatch '^[a-z0-9_][a-z0-9_./-]*$' -or $Path.Split('/') -contains '..' -or
        $Path.Split('/') -contains '.' -or $Path.Contains('//') -or $Files.ContainsKey($Path) -or
        [string]$Entry.sha256 -notmatch '^[a-f0-9]{64}$') {
        throw 'Invalid path in the chat manifest.'
    }
    $Files[$Path] = $Entry.sha256
}
if (-not $Files.ContainsKey('index.html')) { throw 'Missing index in chat manifest.' }
[void][IO.Directory]::CreateDirectory($DestinationRoot)
$Templates = @{}
$Digest = [Security.Cryptography.SHA256]::Create()
try {
    foreach ($RelativePath in $Files.Keys) {
        $SourcePath = [IO.Path]::GetFullPath([IO.Path]::Combine($SourceRoot, $RelativePath))
        $TargetPath = [IO.Path]::GetFullPath([IO.Path]::Combine($DestinationRoot, $RelativePath))
        if (-not $SourcePath.StartsWith($SourcePrefix, [StringComparison]::OrdinalIgnoreCase) -or
            -not $TargetPath.StartsWith($DestinationPrefix, [StringComparison]::OrdinalIgnoreCase)) {
            throw 'A chat asset resolved outside its designated directory.'
        }
        Assert-OrdinaryPath -Path $SourcePath
        $Bytes = [IO.File]::ReadAllBytes($SourcePath)
        $Hash = [BitConverter]::ToString($Digest.ComputeHash($Bytes)).Replace('-', '')
        if ($Hash -ne $Files[$RelativePath]) {
            throw "Chat asset failed verification: $RelativePath. Run GPUmates Setup again."
        }
        if ($RelativePath -in @('index.html', 'sw.js', 'service-worker.js')) {
            $Templates[$RelativePath] = [Text.Encoding]::UTF8.GetString($Bytes)
            continue
        }
        Assert-OrdinaryPath -Path $TargetPath
        $Existing = [IO.FileInfo]::new($TargetPath)
        if ($Existing.Exists -and $Existing.Length -eq $Bytes.Length) {
            $ExistingHash = [BitConverter]::ToString($Digest.ComputeHash([IO.File]::ReadAllBytes($TargetPath))).Replace('-', '')
            if ($ExistingHash -eq $Hash) { continue }
        }
        # Write the same bytes that passed verification.
        [void][IO.Directory]::CreateDirectory($Existing.DirectoryName)
        [IO.File]::WriteAllBytes($TargetPath, $Bytes)
        [IO.File]::SetLastWriteTimeUtc($TargetPath, [IO.File]::GetLastWriteTimeUtc($SourcePath))
    }
}
finally { $Digest.Dispose() }

$IndexTemplate = $Templates['index.html']
if (-not $IndexTemplate.Contains('__GPUMATES_DASHBOARD_URL__')) {
    throw 'The bundled chat index is missing its dashboard placeholder. Rebuild the chat UI.'
}
$IndexPath = Join-Path $DestinationRoot 'index.html'
Assert-OrdinaryPath -Path $IndexPath
$GeneratedIndex = $IndexTemplate.Replace('__GPUMATES_DASHBOARD_URL__', [Net.WebUtility]::HtmlEncode($NormalizedDashboardUrl))
$Utf8NoBom = [Text.UTF8Encoding]::new($false)
[IO.File]::WriteAllText($IndexPath, $GeneratedIndex, $Utf8NoBom)

# The configured index needs its own cache revision when PC1's address changes.
$IndexHash = (Get-FileHash -LiteralPath $IndexPath -Algorithm SHA256).Hash.ToLowerInvariant()
foreach ($Worker in 'sw.js','service-worker.js') {
    if (-not $Templates.ContainsKey($Worker)) { continue }
    $ServiceWorkerTemplate = $Templates[$Worker]
    if (-not $ServiceWorkerTemplate.Contains('__GPUMATES_INDEX_REVISION__')) {
        throw 'The bundled chat service worker is missing its index revision placeholder. Rebuild the chat UI.'
    }
    $ServiceWorkerPath = Join-Path $DestinationRoot $Worker
    Assert-OrdinaryPath -Path $ServiceWorkerPath
    [IO.File]::WriteAllText($ServiceWorkerPath, $ServiceWorkerTemplate.Replace('__GPUMATES_INDEX_REVISION__', $IndexHash), $Utf8NoBom)
}

Write-Output $DestinationRoot
