[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot

# Check full lockfiles. The chat application bundles packages marked dev-only.
function Confirm-PackageAudit([string]$Folder, [string]$Tool, [string[]]$Arguments) {
    Push-Location -LiteralPath (Join-Path $Root $Folder)
    try {
        $Output = & $Tool @Arguments
        $Code = $LASTEXITCODE
        $Report = ($Output -join [Environment]::NewLine) | ConvertFrom-Json -ErrorAction Stop
        if ($null -eq $Report -or $Code -ne 0) {
            $Output | Write-Host
            throw "$Folder audit failed or reported vulnerabilities. Inspect the report before packaging."
        }
        $Count = if ($Folder -eq 'chat') { $Report.metadata.dependencies.total } else { $Report.metadata.totalDependencies }
        if ($Count -lt 1) { throw "No dependencies audited for $Folder." }
        foreach ($Severity in 'info','low','moderate','high','critical') {
            if ($Report.metadata.vulnerabilities.$Severity -ne 0) {
                throw "Unexpected $Severity findings in $Folder."
            }
        }
        Write-Host "[PASS] $Folder full audit, $Count dependencies, zero findings."
    }
    finally { Pop-Location }
}

Confirm-PackageAudit 'dashboard' 'pnpm.cmd' @('audit','--json','--audit-level=low')
Confirm-PackageAudit 'chat' 'npm.cmd' @('audit','--ignore-scripts','--package-lock-only','--include=dev','--audit-level=low','--json')
& (Join-Path $PSScriptRoot 'security\Test-NativeReview.ps1')
& (Join-Path $PSScriptRoot 'Test-NativeAdvisories.ps1')

# A commit lookup supplements the title-based NVD feed. Fail on API errors,
# unknown response shapes, an incomplete page or any published match.
$Query = '{"commit":"2bbde6cd123cb9e344cb7fe4f58746c7f28a204d"}'
$Result = Invoke-RestMethod -Uri 'https://api.osv.dev/v1/query' -Method Post -ContentType 'application/json' -Body $Query -TimeoutSec 35
if ($Result -isnot [pscustomobject] -or $Result.PSObject.Properties['next_page_token']) {
    throw 'OSV did not return a complete commit review.'
}
if ($Result.PSObject.Properties['vulns'] -and @($Result.vulns).Count -gt 0) {
    throw "OSV flags this llama.cpp commit for review: $($Result.vulns.id -join ', ')"
}
Write-Host '[PASS] OSV returned no matches for the pinned llama.cpp commit.'
& (Join-Path $Root 'chat\Test-ChatUiBuild.ps1')
& node.exe --test (Join-Path $Root 'chat\tests\*.test.mjs')
if ($LASTEXITCODE -ne 0) { throw 'Chat tests failed.' }
