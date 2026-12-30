# Release gate. Never fall back to a cached result if NVD cannot be reached.
[CmdletBinding()]
param([string]$ProjectRoot)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
if (-not $ProjectRoot) { $ProjectRoot = Split-Path -Parent $PSScriptRoot }
. (Join-Path $PSScriptRoot 'security\NativeAdvisoryReview.ps1')

$Build = Get-Content -Raw -LiteralPath (Join-Path $ProjectRoot 'scripts\Build-PatchedRpc.ps1')
$Install = Get-Content -Raw -LiteralPath (Join-Path $ProjectRoot 'scripts\Install-LlamaCpp.ps1')
if (-not $Build.Contains("2bbde6cd123cb9e344cb7fe4f58746c7f28a204d") -or
    -not $Install.Contains("/download/b13810'")) {
    throw 'The reviewed llama.cpp version has changed. Review the new runtime against NVD before release.'
}
$Review = Import-Csv -LiteralPath (Join-Path $PSScriptRoot 'security\llama-b13810.csv')
$Uri = 'https://services.nvd.nist.gov/rest/json/cves/2.0?keywordSearch=llama.cpp&resultsPerPage=2000'
for ($Attempt = 1; $Attempt -le 3; $Attempt++) {
    try {
        $Response = Invoke-WebRequest -UseBasicParsing -Uri $Uri -TimeoutSec 35
        # Decode JSON as UTF-8 even when older Windows PowerShell guesses a code page.
        $Json = [Text.Encoding]::UTF8.GetString($Response.RawContentStream.ToArray())
        $Feed = $Json | ConvertFrom-Json
        if ($Feed.format -ne 'NVD_CVE') { throw 'Unexpected NVD response format.' }
        break
    }
    catch {
        if ($Attempt -eq 3) { throw "NVD query failed. Cannot verify llama.cpp security. $($_.Exception.Message)" }
        Write-Warning "NVD unavailable on attempt $Attempt. Retrying."
        Start-Sleep -Seconds (7 * $Attempt)
    }
}
Confirm-NvdReview -Feed $Feed -Review $Review
