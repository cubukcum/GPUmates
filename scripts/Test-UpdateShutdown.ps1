[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$Name = 'GPUmates update (test) ' + [Guid]::NewGuid().ToString('N')
$Base = Join-Path $Temp $Name
$Root = Join-Path $Base 'GPUmates'
$Sibling = Join-Path $Base 'GPUmates-other'
$Helper = Join-Path $Base 'Stop-GPUmatesForUpdate.ps1'
$ErrorPath = Join-Path $Base 'error.txt'
$PowerShell = (Get-Process -Id $PID).Path
$Processes = [Collections.Generic.List[Diagnostics.Process]]::new()

function Start-TestProcess {
    param([string]$Path, [string]$Arguments = '')
    $Options = @{ FilePath = $Path; WorkingDirectory = $Base; WindowStyle = 'Hidden'; PassThru = $true }
    if ($Arguments) { $Options.ArgumentList = $Arguments }
    $Process = Start-Process @Options
    $Processes.Add($Process)
    return $Process
}

function Start-TestService {
    param([string]$Directory, [string]$FileName, [string]$Arguments = '', [switch]$NoExit)
    $Script = Join-Path $Directory "scripts\$FileName.ps1"
    [IO.File]::WriteAllText($Script, 'Start-Sleep -Seconds 120; [Environment]::Exit(0)')
    $Flags = '-NoLogo -NoProfile -ExecutionPolicy Bypass'
    if ($NoExit) { $Flags += ' -NoExit' }
    Start-TestProcess $PowerShell ('{0} -File "{1}" {2}' -f $Flags, $Script, $Arguments)
}

function Invoke-TestShutdown {
    param([string]$Directory, [string]$Role, [int]$ExpectedExit = 0, [switch]$AllowInterruption)
    [IO.File]::Delete($ErrorPath)
    $Arguments = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{0}" -InstallRoot "{1}" -InstalledRole {2} -ErrorPath "{3}"' -f $Helper, $Directory, $Role, $ErrorPath
    if ($AllowInterruption) { $Arguments += ' -AllowInterruption' }
    $HelperProcess = Start-TestProcess $PowerShell $Arguments
    if (-not $HelperProcess.WaitForExit(45000)) { throw 'Shutdown helper timed out.' }
    $Message = if ([IO.File]::Exists($ErrorPath)) { [IO.File]::ReadAllText($ErrorPath) }
    if ($HelperProcess.ExitCode -ne $ExpectedExit -or [bool]$Message -ne [bool]$ExpectedExit) {
        throw "Expected $Role shutdown exit $ExpectedExit, got $($HelperProcess.ExitCode). $Message"
    }
    if ($ExpectedExit -eq 2 -and $Message -notmatch 'connection') { throw "Unclear busy warning: $Message" }
}

function Assert-Running {
    param([Diagnostics.Process[]]$Expected)
    foreach ($Process in $Expected) {
        if ($Process.HasExited) { throw "Unexpected exit of test process $($Process.Id)." }
    }
}

New-Item -ItemType Directory -Path $Base | Out-Null
$Listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
$Connection = $null
try {
    & (Join-Path $PSScriptRoot '..\installer\unified\tests\New-UpdateFixture.ps1') -Base $Base
    $Stub = Join-Path $Base 'idle.exe'
    $StubSource = Join-Path $Base 'idle.cs'
    [IO.File]::WriteAllText($StubSource, @'
class Fixture {
    static void Main(string[] args) {
        using (var client = new System.Net.Sockets.TcpClient()) {
            if (args.Length == 1) client.Connect(System.Net.IPAddress.Loopback, int.Parse(args[0]));
            System.Threading.Thread.Sleep(120000);
        }
    }
}
'@)
    $Compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    & $Compiler /nologo /target:winexe "/out:$Stub" $StubSource
    if ($LASTEXITCODE) { throw 'Cannot compile the disposable test executable.' }
    $Lookalike = Join-Path $Base 'powershell.exe'
    [IO.File]::Copy($Stub, $Lookalike)
    foreach ($Directory in $Root, $Sibling) {
        New-Item -ItemType Directory -Path (Join-Path $Directory 'scripts'), (Join-Path $Directory 'runtime') | Out-Null
        foreach ($File in 'runtime\llama-server.exe', 'runtime\ggml-rpc-server.exe', 'GPUmates-Coordinator.exe') {
            [IO.File]::Copy($Stub, (Join-Path $Directory $File))
        }
    }
    foreach ($Role in 'coordinator', 'worker') {
        $RegistrationPath = Join-Path $Base 'registration.txt'
        [IO.File]::WriteAllText($RegistrationPath, $Role)
        [IO.File]::WriteAllText((Join-Path $Root 'install-role.txt'), $Role)
        [IO.File]::WriteAllText((Join-Path $Sibling 'install-role.txt'), $Role)
        if ($Role -eq 'coordinator') {
            $Runtime = 'runtime\llama-server.exe'
            $Service = 'Start-GPUmatesDashboard'
            $Targets = @(
                Start-TestProcess (Join-Path $Root 'GPUmates-Coordinator.exe')
                Start-TestService $Root 'Start-ModelRouterFromControl'
                Start-TestService $Root $Service
                Start-TestProcess (Join-Path $Root $Runtime)
            )
        }
        else {
            $Runtime = 'runtime\ggml-rpc-server.exe'
            $Service = 'Start-TelemetryFromConfig'
            $Listener.Start()
            $Pending = $Listener.AcceptTcpClientAsync()
            $Targets = @(
                Start-TestService $Root 'Start-WorkerFromConfig' '-ConfigPath "Test Config.json"' -NoExit
                Start-TestService $Root $Service '-ConfigPath "Test Config.json"' -NoExit
                Start-TestProcess (Join-Path $Root $Runtime) $Listener.LocalEndpoint.Port
            )
            if (-not $Pending.Wait(5000)) { throw 'Test worker did not connect over loopback.' }
            $Connection = $Pending.Result
            $Listener.Stop()
        }
        $Decoys = @(
            Start-TestProcess (Join-Path $Sibling $Runtime)
            Start-TestProcess $Lookalike ('-NoProfile -File "{0}\scripts\{1}.ps1"' -f $Root, $Service)
            Start-TestService $Sibling $Service
            # A file path in another script's arguments is not a service launch.
            Start-TestService $Root 'Unrelated' ('-File "{0}\scripts\{1}.ps1"' -f $Root, $Service)
            Start-TestProcess $PowerShell ('-NoProfile -Command Start-Sleep -Seconds 120; # -File "{0}\scripts\{1}.ps1"' -f $Root, $Service)
        )
        Invoke-TestShutdown $Sibling $Role -ExpectedExit 1
        Assert-Running ($Targets + $Decoys)
        [IO.File]::WriteAllText((Join-Path $Root 'install-role.txt'), 'invalid')
        Invoke-TestShutdown $Root $Role -ExpectedExit 1
        Assert-Running ($Targets + $Decoys)
        [IO.File]::WriteAllText((Join-Path $Root 'install-role.txt'), $Role)
        $OtherRole = if ($Role -eq 'worker') { 'coordinator' } else { 'worker' }
        [IO.File]::WriteAllText($RegistrationPath, $OtherRole)
        Invoke-TestShutdown $Root $Role -ExpectedExit 1
        Assert-Running ($Targets + $Decoys)
        [IO.File]::WriteAllText($RegistrationPath, $Role)
        if ($Role -eq 'worker') {
            $Editor = Start-TestService $Root 'Set-WorkerCache'
            Invoke-TestShutdown $Root $Role -ExpectedExit 1 -AllowInterruption
            Assert-Running ($Targets + $Decoys + $Editor)
            $Editor.Kill()
            if (-not $Editor.WaitForExit(5000)) { throw 'Test cache settings window did not close.' }
            Write-Host '[PASS] Approval to interrupt connections does not stop an open settings change.'
            Invoke-TestShutdown $Root $Role -ExpectedExit 2
            Assert-Running ($Targets + $Decoys)
            Invoke-TestShutdown $Root $Role -AllowInterruption
            Write-Host '[PASS] Active worker connection requires approval before stopping any process.'
        }
        else { Invoke-TestShutdown $Root $Role }
        foreach ($Target in $Targets) {
            if (-not $Target.WaitForExit(2000)) { throw "Target $($Target.Id) did not exit." }
        }
        Invoke-TestShutdown $Root $Role
        Assert-Running $Decoys
        Write-Host "[PASS] $Role update rejects mismatched roots and markers, stops only its own processes and retries safely."
    }
}
finally {
    $Listener.Stop()
    if ($Connection) { $Connection.Dispose() }
    foreach ($Process in $Processes) {
        try {
            if (-not $Process.HasExited) { $Process.Kill(); [void]$Process.WaitForExit(5000) }
        }
        finally { $Process.Dispose() }
    }
    $Resolved = (Resolve-Path -LiteralPath $Base).ProviderPath
    if ($Resolved -ne [IO.Path]::Combine($Temp, $Name)) { throw 'Unexpected test directory.' }
    Remove-Item -LiteralPath $Resolved -Recurse -Force
}
