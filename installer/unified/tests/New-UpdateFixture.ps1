[CmdletBinding()]
param([Parameter(Mandatory)][string]$Base)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$Scripts = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..\..\scripts')).ProviderPath

# Run the real shutdown helper against disposable processes. The only replaced
# function reads the installer registration. There is no test mode in Setup.
$Source = [IO.File]::ReadAllText((Join-Path $Scripts 'Stop-GPUmatesForUpdate.ps1'))
$Tokens = $null
$Errors = $null
$Ast = [Management.Automation.Language.Parser]::ParseInput($Source, [ref]$Tokens, [ref]$Errors)
if ($Errors.Count) { throw ($Errors | Out-String) }
$Lookup = @($Ast.EndBlock.Statements | Where-Object {
    $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -eq 'Get-RegisteredUpdate'
})
if ($Lookup.Count -ne 1) { throw 'Cannot isolate the update registration lookup.' }
$Registration = @'
function Get-RegisteredUpdate {
    [pscustomobject]@{
        InstallRoot = Join-Path $PSScriptRoot 'GPUmates'
        InstalledRole = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'registration.txt'))
    }
}
'@
$Extent = $Lookup[0].Extent
$Source = $Source.Remove($Extent.StartOffset, $Extent.EndOffset - $Extent.StartOffset).Insert($Extent.StartOffset, $Registration)
if ($Source -match 'HKLM:|RegistryKey|HKEY_LOCAL_MACHINE') { throw 'Unisolated machine registry access.' }

[IO.File]::WriteAllText((Join-Path $Base 'Stop-GPUmatesForUpdate.ps1'), $Source)
Copy-Item -LiteralPath (Join-Path $Scripts 'Request-ControlCenterExit.ps1') -Destination $Base
