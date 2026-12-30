[CmdletBinding()]
param([string]$CompilerPath)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Compile the actual Pascal wizard code in an unprivileged, fileless test app.
# Replace all OS integration boundaries. The fixture never loads the real
# [Setup], [Run], [Registry], [Files] or uninstallation sections.
$Root = Join-Path (Split-Path -Parent $PSScriptRoot) 'installer\unified'
if (-not $CompilerPath) {
    $CompilerPath = @(
        (Join-Path $env:USERPROFILE 'AppData\Local\Programs\Inno Setup 6\ISCC.exe'),
        (Join-Path $env:ProgramFiles 'Inno Setup 6\ISCC.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe')
    ) | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
}
if (-not $CompilerPath) { throw 'Inno Setup compiler not found.' }

$Setup = [IO.File]::ReadAllText((Join-Path $Root 'GPUmatesUnified.iss'))
$Code = $Setup.Substring($Setup.IndexOf('[Code]') + 6)
$Code = $Code.Substring(0, $Code.IndexOf('procedure CurStepChanged'))
$Code = $Code.Replace('#include "..\coordinator\CoordinatorPorts.iss"', [IO.File]::ReadAllText((Join-Path $Root '..\coordinator\CoordinatorPorts.iss')))
$Code = $Code.Replace('#include "ChangeRole.iss"', [IO.File]::ReadAllText((Join-Path $Root 'ChangeRole.iss')))
$Code = $Code.Remove($Code.IndexOf('function DetectPrivateIP'), $Code.IndexOf('procedure RoleChoiceChanged') - $Code.IndexOf('function DetectPrivateIP'))
$Code = $Code.Remove($Code.IndexOf('function RunSetupCheck'), $Code.IndexOf('function RegisteredUninstaller') - $Code.IndexOf('function RunSetupCheck'))
foreach ($Name in @('InitializeSetup','InitializeWizard','NextButtonClick','ShouldSkipPage','CurPageChanged',
        'PrepareToInstall','UpdateReadyMemo','RegQueryStringValue','RegQueryDWordValue','RegKeyExists',
        'FileExists','Exec','MsgBox','SuppressibleMsgBox','WizardSilent')) {
    $Code = $Code -replace ("\b$Name\b"), ("Fixture" + $Name)
}
$Code = $Code.Replace("ExpandConstant('{app}')",'WizardForm.DirEdit.Text')
if ($Code -match '\b(Exec|ShellExec|ExtractTemporaryFile|Reg\w+Value|RegKeyExists|DeleteFile|FileExists)\s*\(') {
    throw 'Unexpected operating system dependency in test harness.'
}
$Fixture = [IO.File]::ReadAllText((Join-Path $Root 'tests\WizardFixture.iss'))
$Harness = $Fixture.Replace('// INSERT WIZARD CODE', $Code)
$TestRoot = Join-Path ([IO.Path]::GetTempPath()) ('GPUmates-wizard-' + [Guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $TestRoot
try {
    $Source = Join-Path $TestRoot 'Test.iss'
    [IO.File]::WriteAllText($Source, $Harness, [Text.UTF8Encoding]::new($true))
    & $CompilerPath /Q $Source
    if ($LASTEXITCODE) { throw 'Could not compile the isolated installer test.' }
    foreach ($Scenario in @('fresh','coordinator','worker','stale','invalid','blocked','failed','silent',
            'busy-yes','busy-no','busy-silent','stop-failed')) {
        $Log = Join-Path $TestRoot "$Scenario.log"
        $Arguments = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SCENARIO={0} /LOG="{1}"' -f $Scenario, $Log
        if ($Scenario -eq 'silent') { $Arguments += ' /ROLE=worker' }
        if ($Scenario -eq 'busy-silent') { $Arguments += ' /ROLE=coordinator' }
        $Run = Start-Process -FilePath (Join-Path $TestRoot 'WizardTest.exe') -ArgumentList $Arguments -WindowStyle Hidden -PassThru -Wait
        if ($Run.ExitCode -ne 0 -or -not (Select-String -LiteralPath $Log -SimpleMatch "Passed fixture $Scenario" -Quiet)) {
            Get-Content -LiteralPath $Log -Tail 20 | Write-Host
            throw "Wizard fixture failed: $Scenario"
        }
        Write-Host "[PASS] Setup wizard $Scenario"
    }
}
finally {
    $FullTestRoot = [IO.Path]::GetFullPath($TestRoot)
    if ([IO.Path]::GetDirectoryName($FullTestRoot) -ne [IO.Path]::GetTempPath().TrimEnd('\') -or
        [IO.Path]::GetFileName($FullTestRoot) -notmatch '^GPUmates-wizard-[a-f0-9]{32}$') { throw 'Unexpected test folder.' }
    Remove-Item -LiteralPath $FullTestRoot -Recurse -Force
}
