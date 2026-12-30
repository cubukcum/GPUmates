[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
& (Join-Path $PSScriptRoot 'Test-DependencySecurity.ps1')
& (Join-Path $PSScriptRoot 'Test-RuntimeIntegrity.ps1') -Role Release

# An audited lockfile alone does not tell us which dependencies were used to
# generate the checked-in bundles. Always rebuild both from the frozen graph.
Push-Location -LiteralPath (Join-Path $Root 'dashboard')
try {
    & pnpm.cmd install --frozen-lockfile --ignore-scripts
    if ($LASTEXITCODE -ne 0) { throw 'The dashboard install failed or the lockfile is stale.' }
    foreach ($Target in 'build:local','build:control') {
        & pnpm.cmd run $Target
        if ($LASTEXITCODE -ne 0) { throw "The dashboard build failed for $Target." }
    }
}
finally { Pop-Location }
Write-Host '[PASS] Rebuilt the dashboard and Control Center from the audited dependency lock.'
