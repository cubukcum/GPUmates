#define AppVersion "0.4.4"
#define ProjectRoot "..\.."

[Setup]
AppId={{7C45B8B6-583E-4E0B-8E3E-E6686F72614F}
AppName=GPUmates
AppVersion={#AppVersion}
AppVerName=GPUmates {#AppVersion}
AppPublisher=GPUmates local project
AppCopyright=GPUmates contributors and third-party licensors
VersionInfoCompany=GPUmates
VersionInfoDescription=GPUmates unified Coordinator and GPU Worker setup
VersionInfoProductName=GPUmates Setup
VersionInfoProductVersion={#AppVersion}
VersionInfoVersion={#AppVersion}.0
DefaultDirName={code:GetDefaultDirName}
UsePreviousAppDir=no
DefaultGroupName=GPUmates
DisableProgramGroupPage=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.22000
WizardStyle=modern
DisableWelcomePage=no
InfoBeforeFile=SAFETY.txt
OutputDir={#ProjectRoot}\dist\installer
OutputBaseFilename=GPUmates-Setup-{#AppVersion}
Compression=lzma2/ultra64
SolidCompression=yes
SetupLogging=yes
Uninstallable=yes
UninstallDisplayName=GPUmates
CloseApplications=yes
RestartApplications=no
RestartIfNeededByRun=no

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Additional shortcuts:"; Flags: checkedonce

[Dirs]
Name: "{commonappdata}\GPUmates\Worker"; Check: IsWorker
Name: "{commonappdata}\GPUmates\Worker\Logs"; Check: IsWorker

[InstallDelete]
; Only files from obsolete GPUmates payloads. Leave user configuration and caches alone.
Type: files; Name: "{app}\runtime\libomp140.x86_64.dll"
Type: files; Name: "{app}\coordinator\static\assets\index-B7w-H8dT.js"; Check: IsCoordinator
Type: files; Name: "{app}\coordinator\static\assets\index-cn5254A9.js"; Check: IsCoordinator
Type: files; Name: "{app}\coordinator\static\assets\index-BLDuxq1C.js"; Check: IsCoordinator
Type: files; Name: "{app}\coordinator\static\assets\index-CnEjT8DF.js"; Check: IsCoordinator
Type: files; Name: "{app}\coordinator\static\assets\index-BHKx5Ccl.js"; Check: IsCoordinator
Type: files; Name: "{app}\dashboard\static\assets\index-C0_FGvwE.js"; Check: IsCoordinator
Type: files; Name: "{app}\dashboard\static\assets\index-BrjFHLDU.js"; Check: IsCoordinator
Type: files; Name: "{app}\chat\static\_app\immutable\bundle.CYcNW00F.js"; Check: IsCoordinator
Type: files; Name: "{app}\chat\static\_app\immutable\assets\bundle.opWWFVFD.css"; Check: IsCoordinator
Type: files; Name: "{app}\chat\static\workbox-b3c04f83.js"; Check: IsCoordinator

[Files]
; Setup reads these before installation. Put them before the large solid CUDA block.
Source: "{#ProjectRoot}\scripts\Detect-WorkerIP.ps1"; Flags: dontcopy
Source: "{#ProjectRoot}\scripts\Request-ControlCenterExit.ps1"; Flags: dontcopy
Source: "{#ProjectRoot}\scripts\Stop-GPUmatesForUpdate.ps1"; Flags: dontcopy
Source: "{#ProjectRoot}\scripts\Test-CoordinatorInstallReady.ps1"; Flags: dontcopy
Source: "{#ProjectRoot}\scripts\Test-WorkerInstallReady.ps1"; Flags: dontcopy
Source: "{#ProjectRoot}\scripts\Test-GPUmatesRoleChange.ps1"; Flags: dontcopy

; Shared CUDA/ggml runtime is stored once in the unified payload.
Source: "{#ProjectRoot}\runtime\ggml*.dll"; DestDir: "{app}\runtime"; Flags: ignoreversion
Source: "{#ProjectRoot}\runtime\cublas*.dll"; DestDir: "{app}\runtime"; Flags: ignoreversion
Source: "{#ProjectRoot}\runtime\cudart*.dll"; DestDir: "{app}\runtime"; Flags: ignoreversion
Source: "{#ProjectRoot}\runtime\libomp.dll"; DestDir: "{app}\runtime"; Flags: ignoreversion
Source: "{#ProjectRoot}\runtime\LICENSE-LLVM-OpenMP"; DestDir: "{app}\runtime"; Flags: ignoreversion
Source: "{#ProjectRoot}\runtime\gpumates-runtime.json"; DestDir: "{app}\runtime"; Flags: ignoreversion
Source: "{#ProjectRoot}\scripts\Test-RuntimeIntegrity.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion
Source: "{#ProjectRoot}\scripts\GPUmates.Telemetry.psm1"; DestDir: "{app}\scripts"; Flags: ignoreversion
Source: "{#ProjectRoot}\scripts\Uninstall-GPUmatesRole.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion
Source: "{#ProjectRoot}\installer\worker\THIRD-PARTY-NOTICES.txt"; DestDir: "{app}"; Flags: ignoreversion
Source: "SAFETY.txt"; DestDir: "{app}"; Flags: ignoreversion

; Coordinator role.
Source: "{#ProjectRoot}\dist\coordinator\GPUmates-Coordinator.exe"; DestDir: "{app}"; Flags: ignoreversion; Check: IsCoordinator
Source: "{#ProjectRoot}\runtime\llama-server.exe"; DestDir: "{app}\runtime"; Flags: ignoreversion; Check: IsCoordinator
Source: "{#ProjectRoot}\runtime\llama*.dll"; DestDir: "{app}\runtime"; Flags: ignoreversion; Check: IsCoordinator
Source: "{#ProjectRoot}\runtime\mtmd.dll"; DestDir: "{app}\runtime"; Flags: ignoreversion; Check: IsCoordinator
Source: "{#ProjectRoot}\scripts\Start-GPUmatesControlCenter.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion; Check: IsCoordinator
Source: "{#ProjectRoot}\scripts\Start-ModelRouter.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion; Check: IsCoordinator
Source: "{#ProjectRoot}\scripts\Start-ModelRouterFromControl.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion; Check: IsCoordinator
Source: "{#ProjectRoot}\scripts\Prepare-GPUmatesChatUi.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion; Check: IsCoordinator
Source: "{#ProjectRoot}\scripts\Start-GPUmatesDashboard.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion; Check: IsCoordinator
Source: "{#ProjectRoot}\scripts\Configure-CoordinatorFirewall.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion; Check: IsCoordinator
Source: "{#ProjectRoot}\scripts\Configure-DashboardFirewall.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion; Check: IsCoordinator
Source: "{#ProjectRoot}\scripts\Register-WorkerOnCoordinator.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion; Check: IsCoordinator
Source: "{#ProjectRoot}\scripts\Apply-CoordinatorSharing.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion; Check: IsCoordinator
Source: "{#ProjectRoot}\scripts\Uninstall-Coordinator.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion; Check: IsCoordinator
Source: "{#ProjectRoot}\scripts\Install-Coordinator.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion; Check: IsCoordinator
Source: "{#ProjectRoot}\scripts\GPUmates.Network.psm1"; DestDir: "{app}\scripts"; Flags: ignoreversion; Check: IsCoordinator
Source: "{#ProjectRoot}\dashboard\static\*"; DestDir: "{app}\dashboard\static"; Flags: ignoreversion recursesubdirs createallsubdirs; Check: IsCoordinator
Source: "{#ProjectRoot}\coordinator\static\*"; DestDir: "{app}\coordinator\static"; Flags: ignoreversion recursesubdirs createallsubdirs; Check: IsCoordinator
Source: "{#ProjectRoot}\chat\static\*"; DestDir: "{app}\chat\static"; Flags: ignoreversion recursesubdirs createallsubdirs; Check: IsCoordinator
Source: "{#ProjectRoot}\installer\coordinator\README-INSTALLED.txt"; DestDir: "{app}"; DestName: "README.txt"; Flags: ignoreversion; Check: IsCoordinator
Source: "ROLE-COORDINATOR.txt"; DestDir: "{app}"; DestName: "install-role.txt"; Flags: ignoreversion; Check: IsCoordinator

; Worker role.
Source: "{#ProjectRoot}\runtime\ggml-rpc-server.exe"; DestDir: "{app}\runtime"; Flags: ignoreversion; Check: IsWorker
Source: "{#ProjectRoot}\scripts\Start-Worker.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion; Check: IsWorker
Source: "{#ProjectRoot}\scripts\GPUmates.Worker.psm1"; DestDir: "{app}\scripts"; Flags: ignoreversion; Check: IsWorker
Source: "{#ProjectRoot}\scripts\Configure-WorkerFirewall.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion; Check: IsWorker
Source: "{#ProjectRoot}\scripts\Start-TelemetryAgent.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion; Check: IsWorker
Source: "{#ProjectRoot}\scripts\Configure-MetricsFirewall.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion; Check: IsWorker
Source: "{#ProjectRoot}\scripts\Set-WorkerConfiguration.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion; Check: IsWorker
Source: "{#ProjectRoot}\scripts\Start-WorkerFromConfig.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion; Check: IsWorker
Source: "{#ProjectRoot}\scripts\Start-TelemetryFromConfig.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion; Check: IsWorker
Source: "{#ProjectRoot}\scripts\Start-WorkerStack.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion; Check: IsWorker
Source: "{#ProjectRoot}\scripts\Clear-WorkerAgentKey.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion; Check: IsWorker
Source: "{#ProjectRoot}\scripts\Show-WorkerStatus.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion; Check: IsWorker
Source: "{#ProjectRoot}\scripts\Set-WorkerCache.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion; Check: IsWorker
Source: "{#ProjectRoot}\scripts\Install-Worker.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion; Check: IsWorker
Source: "{#ProjectRoot}\scripts\Uninstall-Worker.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion; Check: IsWorker
Source: "README-WORKER.txt"; DestDir: "{app}"; DestName: "README.txt"; Flags: ignoreversion; Check: IsWorker
Source: "ROLE-WORKER.txt"; DestDir: "{app}"; DestName: "install-role.txt"; Flags: ignoreversion; Check: IsWorker

[Icons]
Name: "{autoprograms}\GPUmates Coordinator\GPUmates Coordinator"; Filename: "{app}\GPUmates-Coordinator.exe"; WorkingDir: "{app}"; Comment: "Open the local PC1 GPU cluster Control Center"; Check: IsCoordinator
Name: "{autoprograms}\GPUmates Coordinator\Readme and safety"; Filename: "{app}\README.txt"; Check: IsCoordinator
Name: "{autodesktop}\GPUmates Coordinator"; Filename: "{app}\GPUmates-Coordinator.exe"; WorkingDir: "{app}"; Tasks: desktopicon; Check: IsCoordinator
Name: "{autoprograms}\GPUmates Worker\Start GPUmates Worker"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoLogo -NoProfile -ExecutionPolicy Bypass -File ""{app}\scripts\Start-WorkerStack.ps1"""; WorkingDir: "{app}"; Check: IsWorker
Name: "{autoprograms}\GPUmates Worker\GPUmates Worker Status"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoLogo -NoProfile -ExecutionPolicy Bypass -File ""{app}\scripts\Show-WorkerStatus.ps1"" -Interactive"; WorkingDir: "{app}"; Check: IsWorker
Name: "{autoprograms}\GPUmates Worker\Open GPU Dashboard"; Filename: "{code:GetDashboardUrl}"; Check: IsWorker
Name: "{autoprograms}\GPUmates Worker\GPUmates Worker Cache Settings"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoLogo -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File ""{app}\scripts\Set-WorkerCache.ps1"""; WorkingDir: "{app}"; Comment: "Enable, disable, inspect, or clear the persistent worker tensor cache"; Check: IsWorker
Name: "{autoprograms}\GPUmates Worker\Forget saved AgentKey"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoLogo -NoProfile -ExecutionPolicy Bypass -NoExit -File ""{app}\scripts\Clear-WorkerAgentKey.ps1"""; WorkingDir: "{app}"; Check: IsWorker
Name: "{autoprograms}\GPUmates Worker\Readme and safety"; Filename: "{app}\README.txt"; Check: IsWorker
Name: "{autodesktop}\Start GPUmates Worker"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoLogo -NoProfile -ExecutionPolicy Bypass -File ""{app}\scripts\Start-WorkerStack.ps1"""; WorkingDir: "{app}"; Tasks: desktopicon; Check: IsWorker

[Run]
Filename: "{app}\GPUmates-Coordinator.exe"; Description: "Open GPUmates Coordinator now"; Flags: postinstall runasoriginaluser skipifsilent nowait; Check: IsCoordinator
Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoLogo -NoProfile -ExecutionPolicy Bypass -File ""{app}\scripts\Start-WorkerStack.ps1"""; Description: "Start GPUmates Worker now"; Flags: postinstall runasoriginaluser skipifsilent nowait; Check: IsWorker

[UninstallRun]
Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoLogo -NoProfile -ExecutionPolicy Bypass -File ""{app}\scripts\Uninstall-GPUmatesRole.ps1"""; Flags: runhidden waituntilterminated; RunOnceId: "GPUmatesUnifiedCleanup"

[Registry]
Root: HKLM; Subkey: "Software\GPUmates\Unified"; ValueType: string; ValueName: "InstallRole"; ValueData: "{code:GetSelectedRole}"; Flags: uninsdeletevalue
Root: HKLM; Subkey: "Software\GPUmates\Unified"; ValueType: string; ValueName: "InstallPath"; ValueData: "{app}"; Flags: uninsdeletevalue uninsdeletekeyifempty
Root: HKLM; Subkey: "Software\GPUmates\Unified"; ValueType: string; ValueName: "NodeName"; ValueData: "{code:GetNodeName}"; Flags: uninsdeletevalue
Root: HKLM; Subkey: "Software\GPUmates\Unified"; ValueType: string; ValueName: "CoordinatorIP"; ValueData: "{code:GetCoordinatorIP}"; Flags: uninsdeletevalue
Root: HKLM; Subkey: "Software\GPUmates\Unified"; ValueType: string; ValueName: "WorkerIP"; ValueData: "{code:GetWorkerIP}"; Flags: uninsdeletevalue; Check: IsWorker
Root: HKLM; Subkey: "Software\GPUmates\Worker"; ValueType: dword; ValueName: "CacheEnabled"; ValueData: "{code:GetCacheEnabledRegistryValue}"; Flags: uninsdeletevalue uninsdeletekeyifempty; Check: IsWorker
Root: HKLM; Subkey: "Software\GPUmates\Coordinator"; ValueType: string; ValueName: "RouterPort"; ValueData: "{code:GetRouterPort}"; Flags: uninsdeletevalue uninsdeletekeyifempty; Check: IsCoordinator
Root: HKLM; Subkey: "Software\GPUmates\Coordinator"; ValueType: string; ValueName: "DashboardPort"; ValueData: "{code:GetCoordinatorDashboardPort}"; Flags: uninsdeletevalue; Check: IsCoordinator
Root: HKLM; Subkey: "Software\GPUmates\Coordinator"; ValueType: string; ValueName: "ControlPort"; ValueData: "{code:GetControlPort}"; Flags: uninsdeletevalue; Check: IsCoordinator
Root: HKLM; Subkey: "Software\GPUmates\Unified"; ValueType: string; ValueName: "DashboardPort"; ValueData: "{code:GetWorkerDashboardPort}"; Flags: uninsdeletevalue; Check: IsWorker

[Code]
const
  UnifiedKey = 'Software\GPUmates\Unified';
  UpdateHelper = 'Stop-GPUmatesForUpdate.ps1';
  ConnectionsActive = 'GPUmatesConnectionsActive';
  UninstallKey = 'Software\Microsoft\Windows\CurrentVersion\Uninstall\{7C45B8B6-583E-4E0B-8E3E-E6686F72614F}_is1';

var
  RolePage: TInputOptionWizardPage;
  EditSettings: TNewCheckBox;
  PreviousRole, PreviousRoot: String;
  RoleChangeConfirmed, RemovalStarted, RefreshIdentity: Boolean;
  CoordinatorPage: TInputQueryWizardPage;
  WorkerPage: TInputQueryWizardPage;
  CachePage: TInputOptionWizardPage;
  CoordinatorPortsPage: TInputQueryWizardPage;

#include "..\coordinator\CoordinatorPorts.iss"

function IsExistingWorkerInstall: Boolean;
var
  InstalledRole: String;
begin
  Result := False;
  if RegQueryStringValue(HKLM64, 'Software\GPUmates\Unified', 'InstallRole', InstalledRole) then
    Result := CompareText(Trim(InstalledRole), 'worker') = 0;
end;

function ReadStoredCacheEnabled: Boolean;
var
  StoredValue: Cardinal;
begin
  if RegQueryDWordValue(HKLM64, 'Software\GPUmates\Worker', 'CacheEnabled', StoredValue) then
    Result := StoredValue <> 0
  else
    Result := not IsExistingWorkerInstall;
end;

function GetCacheParameter: String;
begin
  Result := Trim(ExpandConstant('{param:CACHE|}'));
end;

function GetInitialCacheEnabled: Boolean;
var
  CacheParam: String;
begin
  CacheParam := GetCacheParameter;
  if CacheParam = '0' then
    Result := False
  else if CacheParam = '1' then
    Result := True
  else
    Result := ReadStoredCacheEnabled;
end;

function IsCacheEnabled: Boolean;
begin
  if CachePage <> nil then
    Result := CachePage.Values[0]
  else
    Result := ReadStoredCacheEnabled;
end;

function GetCacheEnabledRegistryValue(Param: String): String;
begin
  if IsCacheEnabled then
    Result := '1'
  else
    Result := '0';
end;

function NormalizeRole(const Value: String): String;
begin
  Result := Lowercase(Trim(Value));
  if (Result <> 'coordinator') and (Result <> 'worker') then
    Result := '';
end;

function GetRoleParameter: String;
begin
  Result := NormalizeRole(ExpandConstant('{param:ROLE|}'));
end;

function ReadInstalledRole: String;
var
  Value: String;
begin
  Result := '';
  if RegQueryStringValue(HKLM64, 'Software\GPUmates\Unified', 'InstallRole', Value) then
    Result := NormalizeRole(Value);
end;

function ReadStoredSetting(const ValueName: String): String;
var
  Value: String;
begin
  Result := '';
  if RegQueryStringValue(HKLM64, 'Software\GPUmates\Unified', ValueName, Value) then
    Result := Trim(Value);
end;

function SelectedRole: String;
begin
  if RolePage <> nil then
  begin
    if PreviousRole = 'worker' then
    begin
      if RolePage.SelectedValueIndex = 0 then Result := 'worker'
      else Result := 'coordinator';
    end
    else if RolePage.SelectedValueIndex = 1 then
      Result := 'worker'
    else
      Result := 'coordinator';
  end
  else
  begin
    Result := GetRoleParameter;
    if Result = '' then
      Result := ReadInstalledRole;
    if Result = '' then
      Result := 'coordinator';
  end;
end;

function ChangingRole: Boolean;
begin
  Result := (PreviousRole <> '') and (SelectedRole <> PreviousRole);
end;

function PreserveSettings: Boolean;
begin
  Result := False;
  if (PreviousRole <> '') and not WizardSilent and not ChangingRole then
    Result := not EditSettings.Checked;
end;

function RoleLabel(const Role: String): String;
begin
  if Role = 'worker' then Result := 'GPU Worker'
  else Result := 'Main PC';
end;

function GetSelectedRole(Param: String): String;
begin
  Result := SelectedRole;
end;

function IsCoordinator: Boolean;
begin
  Result := SelectedRole = 'coordinator';
end;

function IsWorker: Boolean;
begin
  Result := SelectedRole = 'worker';
end;

function RoleDefaultDirectory(const Role: String): String;
begin
  if Role = 'worker' then
    Result := ExpandConstant('{autopf}\GPUmates\Worker')
  else
    Result := ExpandConstant('{autopf}\GPUmates\Coordinator');
end;

function GetDefaultDirName(Param: String): String;
var
  ExistingPath: String;
begin
  if RegQueryStringValue(HKLM64, 'Software\GPUmates\Unified', 'InstallPath', ExistingPath) and
     (ReadInstalledRole = SelectedRole) then
    Result := ExistingPath
  else
    Result := RoleDefaultDirectory(SelectedRole);
end;

function LegacyKeyExists(const ProductId: String): Boolean;
var
  Key: String;
begin
  Key := 'Software\Microsoft\Windows\CurrentVersion\Uninstall\' + ProductId;
  Result := RegKeyExists(HKLM64, Key) or RegKeyExists(HKLM32, Key) or RegKeyExists(HKCU, Key);
end;

function InitializeSetup: Boolean;
var
  SuppliedRole, CacheParam: String;
begin
  Result := False;
  CacheParam := GetCacheParameter;
  if (CacheParam <> '') and (CacheParam <> '0') and (CacheParam <> '1') then
  begin
    MsgBox('CACHE must be 1 (enabled) or 0 (disabled).', mbError, MB_OK);
    Exit;
  end;
  SuppliedRole := Lowercase(Trim(ExpandConstant('{param:ROLE|}')));
  if (SuppliedRole <> '') and (NormalizeRole(SuppliedRole) = '') then
  begin
    MsgBox('ROLE must be coordinator or worker.', mbError, MB_OK);
    Exit;
  end;
  PreviousRole := ReadInstalledRole;
  PreviousRoot := ReadStoredSetting('InstallPath');
  if ((PreviousRole = '') and RegKeyExists(HKLM64, UninstallKey)) or
     ((PreviousRole <> '') and (PreviousRoot = '')) then
  begin
    SuppressibleMsgBox('The previous GPUmates installation is incomplete. Repair or remove it in Windows Settings before installing again.', mbError, MB_OK, IDOK);
    Exit;
  end;
  if WizardSilent and (SuppliedRole <> '') and (PreviousRole <> '') and
     (SuppliedRole <> PreviousRole) then
  begin
    Log('Changing roles requires interactive Setup and confirmation.');
    Exit;
  end;
  if LegacyKeyExists('{2E94DD0C-C7F2-44C8-B59D-D55799DB7A61}_is1') or
     LegacyKeyExists('{B02F5DF2-444F-47E0-8EEE-1D6A8864C125}_is1') then
  begin
    MsgBox('An older standalone GPUmates Worker or Coordinator is installed. Uninstall it first, then run this unified Setup again. Existing role data is retained for migration.', mbError, MB_OK);
    Exit;
  end;
  Result := True;
end;

function DetectPrivateIP(const PreferredIP: String): String;
var
  PowerShellExe, ScriptPath, OutputPath, Params: String;
  DetectedText: AnsiString;
  ResultCode: Integer;
begin
  Result := '';
  try
    if not FileExists(ExpandConstant('{tmp}\Detect-WorkerIP.ps1')) then
      ExtractTemporaryFile('Detect-WorkerIP.ps1');
    PowerShellExe := ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe');
    ScriptPath := ExpandConstant('{tmp}\Detect-WorkerIP.ps1');
    OutputPath := ExpandConstant('{tmp}\gpumates-detected-ip.txt');
    Params := '-NoLogo -NoProfile -ExecutionPolicy Bypass -File "' + ScriptPath + '" -OutputPath "' + OutputPath + '"';
    if PreferredIP <> '' then Params := Params + ' -PreferredIP "' + PreferredIP + '"';
    if Exec(PowerShellExe, Params, '', SW_HIDE, ewWaitUntilTerminated, ResultCode) and
       (ResultCode = 0) and LoadStringFromFile(OutputPath, DetectedText) then
      Result := Trim(String(DetectedText));
    DeleteFile(OutputPath);
  except
    Result := '';
  end;
end;

procedure RoleChoiceChanged(Sender: TObject);
begin
  EditSettings.Enabled := not ChangingRole;
end;

procedure CreateRolePage;
var
  OtherRole: String;
begin
  if PreviousRole = '' then
  begin
    RolePage := CreateInputOptionPage(wpInfoBefore, 'Choose this computer''s role',
      'Install one role on this PC',
      'Choose Main PC on the computer that stores your GGUF models. Other GPU computers use Worker.', True, False);
    RolePage.Add('Main PC / Coordinator - manage models, devices and sharing');
    RolePage.Add('GPU Worker - contribute this PC''s GPU to the Main PC');
    if GetRoleParameter = 'worker' then RolePage.SelectedValueIndex := 1
    else RolePage.SelectedValueIndex := 0;
    Exit;
  end;

  if PreviousRole = 'worker' then OtherRole := 'coordinator' else OtherRole := 'worker';
  RolePage := CreateInputOptionPage(wpInfoBefore, 'Update GPUmates',
    'This PC is currently set up as ' + RoleLabel(PreviousRole) + '.',
    'Keep your current setup or choose a different role. You can review the changes before installation.', True, False);
  RolePage.Add('Keep my role and settings (' + RoleLabel(PreviousRole) + ')');
  RolePage.Add('Change this PC''s role to ' + RoleLabel(OtherRole));
  if GetRoleParameter = OtherRole then RolePage.SelectedValueIndex := 1
  else RolePage.SelectedValueIndex := 0;
  RolePage.CheckListBox.Height := ScaleY(62);
  EditSettings := TNewCheckBox.Create(RolePage);
  EditSettings.Parent := RolePage.Surface;
  EditSettings.Top := RolePage.CheckListBox.Top + RolePage.CheckListBox.Height + ScaleY(4);
  EditSettings.Left := RolePage.CheckListBox.Left;
  EditSettings.Width := RolePage.SurfaceWidth;
  EditSettings.Caption := 'Edit settings for my current role';
  EditSettings.Checked := ExpandConstant('{param:NODENAME|}{param:COORDINATORIP|}{param:WORKERIP|}{param:ROUTERPORT|}{param:DASHBOARDPORT|}{param:CONTROLPORT|}{param:CACHE|}') <> '';
  RolePage.CheckListBox.OnClickCheck := @RoleChoiceChanged;
  RoleChoiceChanged(nil);
end;

procedure InitializeWizard;
var
  NodeParam, CoordinatorParam, WorkerParam, DashboardPortParam: String;
begin
  CreateRolePage;

  CoordinatorPage := CreateInputQueryPage(
    RolePage.ID,
    'Main PC network identity',
    'Confirm the Coordinator name and private IPv4 address',
    'Use this PC''s own private network address. Add other computers in the Control Center.'
  );
  CoordinatorPage.Add('Coordinator name:', False);
  CoordinatorPage.Add('This Main PC IPv4:', False);
  CreateCoordinatorPortsPage(CoordinatorPage.ID);

  WorkerPage := CreateInputQueryPage(
    CoordinatorPortsPage.ID,
    'Worker private LAN configuration',
    'Choose the Main PC and this worker address',
    'Enter the Main PC''s address and dashboard port. Confirm the detected address belongs to this worker.'
  );
  WorkerPage.Add('Worker name:', False);
  WorkerPage.Add('Coordinator / Main PC IPv4:', False);
  WorkerPage.Add('This worker PC IPv4:', False);
  WorkerPage.Add('Main PC dashboard port:', False);

  NodeParam := Trim(ExpandConstant('{param:NODENAME|}'));
  if NodeParam = '' then
    NodeParam := ReadStoredSetting('NodeName');
  if NodeParam = '' then
    NodeParam := GetEnv('COMPUTERNAME');
  CoordinatorPage.Values[0] := NodeParam;
  WorkerPage.Values[0] := NodeParam;
  CoordinatorParam := Trim(ExpandConstant('{param:COORDINATORIP|}'));
  // CoordinatorIP means this PC on Main and the remote PC on Worker.
  CoordinatorPage.Values[1] := CoordinatorParam;
  WorkerPage.Values[1] := CoordinatorParam;
  if CoordinatorParam = '' then
  begin
    if PreviousRole = 'coordinator' then CoordinatorPage.Values[1] := ReadStoredSetting('CoordinatorIP');
    if PreviousRole = 'worker' then WorkerPage.Values[1] := ReadStoredSetting('CoordinatorIP');
  end;
  WorkerParam := Trim(ExpandConstant('{param:WORKERIP|}'));
  if (WorkerParam = '') and (PreviousRole = 'worker') then
    WorkerParam := ReadStoredSetting('WorkerIP');
  WorkerPage.Values[2] := WorkerParam;
  DashboardPortParam := Trim(ExpandConstant('{param:DASHBOARDPORT|}'));
  if (DashboardPortParam = '') and (PreviousRole = 'worker') then
    DashboardPortParam := ReadStoredSetting('DashboardPort');
  if DashboardPortParam = '' then DashboardPortParam := '8090';
  WorkerPage.Values[3] := DashboardPortParam;

  CachePage := CreateInputOptionPage(
    WorkerPage.ID,
    'Faster repeat model loads',
    'Keep remotely loaded model tensors on this Worker',
    'Recommended only on a trusted PC you own. The first load still uses the network; later loads can reuse raw tensor data that persists on this PC and uses disk space. Disabling caching does not delete existing tensor files; use Start Menu > GPUmates Worker > GPUmates Worker Cache Settings > Clear cache to remove them.',
    False,
    False
  );
  CachePage.Add('Enable persistent worker tensor cache (recommended)');
  CachePage.Values[0] := GetInitialCacheEnabled;
end;

function ShouldSkipPage(PageID: Integer): Boolean;
begin
  Result := (((PageID = CoordinatorPage.ID) or (PageID = CoordinatorPortsPage.ID)) and
             (IsWorker or PreserveSettings)) or
            (((PageID = WorkerPage.ID) or (PageID = CachePage.ID)) and
             (IsCoordinator or PreserveSettings)) or
            ((PageID = wpSelectDir) and (PreviousRole <> '') and not ChangingRole);
end;

procedure CurPageChanged(CurPageID: Integer);
begin
  if (CurPageID = CoordinatorPage.ID) and (Trim(CoordinatorPage.Values[1]) = '') then
    CoordinatorPage.Values[1] := DetectPrivateIP('');
  if (CurPageID = WorkerPage.ID) and (Trim(WorkerPage.Values[2]) = '') then
    WorkerPage.Values[2] := DetectPrivateIP('');
end;

function IsPrivateIPv4(const Value: String): Boolean;
var
  Text, Part: String;
  PartIndex, I, Number, A, B, C, D: Integer;
begin
  Result := False;
  Text := Trim(Value) + '.';
  Part := '';
  PartIndex := 0;
  A := -1; B := -1; C := -1; D := -1;
  for I := 1 to Length(Text) do
  begin
    if Text[I] = '.' then
    begin
      if (Part = '') or (Length(Part) > 3) or ((Length(Part) > 1) and (Copy(Part, 1, 1) = '0')) or (PartIndex > 3) then Exit;
      Number := StrToIntDef(Part, -1);
      case PartIndex of
        0: A := Number;
        1: B := Number;
        2: C := Number;
        3: D := Number;
      end;
      Part := '';
      PartIndex := PartIndex + 1;
    end
    else
    begin
      if (Text[I] < '0') or (Text[I] > '9') then Exit;
      Part := Part + Text[I];
    end;
  end;
  if (PartIndex <> 4) or (A < 0) or (A > 255) or (B < 0) or (B > 255) or
     (C < 0) or (C > 255) or (D < 0) or (D > 255) then Exit;
  Result := (A = 10) or ((A = 172) and (B >= 16) and (B <= 31)) or
            ((A = 192) and (B = 168));
end;

function IsValidNodeName(const Value: String): Boolean;
var
  I: Integer;
  Allowed: String;
begin
  Result := False;
  if (Length(Trim(Value)) < 1) or (Length(Trim(Value)) > 64) then Exit;
  Allowed := 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 ._-';
  for I := 1 to Length(Value) do
    if Pos(Value[I], Allowed) = 0 then Exit;
  Result := True;
end;

function ValidateCurrentRole(var ErrorText: String; CheckPorts: Boolean): Boolean;
begin
  ErrorText := '';
  if IsCoordinator then
  begin
    if not IsValidNodeName(CoordinatorPage.Values[0]) then
      ErrorText := 'Coordinator name may contain only letters, numbers, spaces, dots, underscores, and hyphens.'
    else if not IsPrivateIPv4(CoordinatorPage.Values[1]) then
      ErrorText := 'Main PC IP must be one private IPv4 address.'
    else if CheckPorts and not ValidateCoordinatorPorts(ErrorText) then
      Exit;
  end
  else
  begin
    if not IsValidNodeName(WorkerPage.Values[0]) then
      ErrorText := 'Worker name may contain only letters, numbers, spaces, dots, underscores, and hyphens.'
    else if not IsPrivateIPv4(WorkerPage.Values[1]) then
      ErrorText := 'Coordinator IP must be one private IPv4 address.'
    else if not IsPrivateIPv4(WorkerPage.Values[2]) then
      ErrorText := 'Worker IP must be one private IPv4 address assigned to this PC.'
    else if CompareText(Trim(WorkerPage.Values[1]), Trim(WorkerPage.Values[2])) = 0 then
      ErrorText := 'Coordinator and worker IPs must be different.'
    else if not IsValidTcpPort(WorkerPage.Values[3]) then
      ErrorText := 'Main PC dashboard port must be a whole number from 1024 to 65535.';
  end;
  Result := ErrorText = '';
end;

function SavedPort(const Name, DefaultPort: String): String;
begin
  if not RegQueryStringValue(HKLM64, 'Software\GPUmates\Coordinator', Name, Result) then
    Result := DefaultPort;
end;

procedure LoadPreservedSettings;
var
  LocalPage: TInputQueryWizardPage;
  LocalField: Integer;
  LocalIP, Detected, ValidationError: String;
begin
  // Re-read the saved settings even after Back. Abandoned edits and command
  // line overrides must not leak into a "Keep" update.
  if IsWorker then
  begin
    LocalPage := WorkerPage;
    LocalField := 2;
    WorkerPage.Values[1] := ReadStoredSetting('CoordinatorIP');
    WorkerPage.Values[2] := ReadStoredSetting('WorkerIP');
    WorkerPage.Values[3] := ReadStoredSetting('DashboardPort');
    if WorkerPage.Values[3] = '' then WorkerPage.Values[3] := '8090';
    CachePage.Values[0] := ReadStoredCacheEnabled;
  end
  else
  begin
    LocalPage := CoordinatorPage;
    LocalField := 1;
    CoordinatorPage.Values[1] := ReadStoredSetting('CoordinatorIP');
    CoordinatorPortsPage.Values[0] := SavedPort('RouterPort', '8080');
    CoordinatorPortsPage.Values[1] := SavedPort('DashboardPort', '8090');
    CoordinatorPortsPage.Values[2] := SavedPort('ControlPort', '8091');
  end;
  LocalPage.Values[0] := ReadStoredSetting('NodeName');
  LocalIP := LocalPage.Values[LocalField];
  if IsPrivateIPv4(LocalIP) then Detected := DetectPrivateIP(LocalIP)
  else Detected := DetectPrivateIP('');
  if (LocalIP <> Detected) or not ValidateCurrentRole(ValidationError, True) then
  begin
    EditSettings.Checked := True;
    if IsPrivateIPv4(Detected) then LocalPage.Values[LocalField] := Detected;
    MsgBox('Some saved network settings need attention. Review the address and ports on the next screens before updating.', mbInformation, MB_OK);
  end;
end;

function RoleChangeNotice: String;
begin
  if PreviousRole = 'coordinator' then
    Result := 'Setup will remove the Main PC app, shortcuts and sharing rules. Your saved settings, keys, model list and GGUF files stay on this PC. The worker will need the new Main PC''s AgentKey.'
  else
    Result := 'Setup will remove the worker app, shortcuts, firewall rules, worker settings, logs and the installing user''s saved worker key. Cached tensors stay on disk. Previous Main PC settings may be reused.';
end;

function NextButtonClick(CurPageID: Integer): Boolean;
var
  ErrorText: String;
begin
  Result := True;
  if CurPageID = RolePage.ID then
  begin
    RoleChangeConfirmed := False;
    if (PreviousRole <> '') and not ChangingRole then
      WizardForm.DirEdit.Text := PreviousRoot
    else if not WizardSilent then
      WizardForm.DirEdit.Text := RoleDefaultDirectory(SelectedRole);
    if PreserveSettings then LoadPreservedSettings;
    Exit;
  end;
  if (CurPageID = CoordinatorPage.ID) or (CurPageID = CoordinatorPortsPage.ID) or (CurPageID = WorkerPage.ID) then
  begin
    if not ValidateCurrentRole(ErrorText, CurPageID <> CoordinatorPage.ID) then
    begin
      SuppressibleMsgBox(ErrorText, mbError, MB_OK, IDOK);
      Result := False;
    end;
  end;
  if (CurPageID = wpReady) and ChangingRole then
  begin
    RoleChangeConfirmed := False;
    if not WizardSilent then
      RoleChangeConfirmed := MsgBox('Change this PC from ' + RoleLabel(PreviousRole) +
        ' to ' + RoleLabel(SelectedRole) + '?' + #13#10#13#10 + RoleChangeNotice + #13#10#13#10 +
        'If installation is interrupted after removal, run Setup again.',
        mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES;
    Result := RoleChangeConfirmed;
  end;
end;

function GetCoordinatorIP(Param: String): String;
begin
  if IsCoordinator then
    Result := Trim(CoordinatorPage.Values[1])
  else
    Result := Trim(WorkerPage.Values[1]);
end;

function GetWorkerIP(Param: String): String;
begin
  Result := Trim(WorkerPage.Values[2]);
end;

function GetNodeName(Param: String): String;
begin
  if IsCoordinator then
    Result := Trim(CoordinatorPage.Values[0])
  else
    Result := Trim(WorkerPage.Values[0]);
end;

function GetWorkerDashboardPort(Param: String): String;
begin
  Result := Trim(WorkerPage.Values[3]);
end;

function GetDashboardUrl(Param: String): String;
begin
  Result := 'http://' + Trim(WorkerPage.Values[1]) + ':' + GetWorkerDashboardPort('');
end;

function UpdateReadyMemo(Space, NewLine, MemoUserInfoInfo, MemoDirInfo,
  MemoTypeInfo, MemoComponentsInfo, MemoGroupInfo, MemoTasksInfo: String): String;
begin
  if ChangingRole then
    Result := 'Change from ' + RoleLabel(PreviousRole) + ' to ' + RoleLabel(SelectedRole) +
      NewLine + RoleChangeNotice
  else if PreserveSettings then
    Result := 'Keep ' + RoleLabel(SelectedRole) + ' and its settings'
  else Result := 'Set up ' + RoleLabel(SelectedRole);
  if PreviousRole <> '' then
    Result := Result + NewLine + NewLine +
      'Install will stop GPUmates on this PC. Save changes and finish any jobs first.';
  Result := Result + NewLine + NewLine + GetNodeName('');
  if IsCoordinator then
    Result := Result + '  (' + GetCoordinatorIP('') + ')' + NewLine +
      'Chat ' + GetRouterPort('') + '    Dashboard ' + GetCoordinatorDashboardPort('') +
      '    Control Center ' + GetControlPort('')
  else
  begin
    Result := Result + '  (' + GetWorkerIP('') + ')' + NewLine +
      'Main PC ' + GetCoordinatorIP('') + '    Dashboard ' + GetWorkerDashboardPort('');
    if IsCacheEnabled then Result := Result + NewLine + 'Worker tensor cache enabled'
    else Result := Result + NewLine + 'Worker tensor cache disabled';
  end;
  Result := Result + NewLine + NewLine + MemoDirInfo + NewLine + MemoTasksInfo;
end;

function RunSetupCheck(const ScriptName, Arguments: String): String;
var
  ScriptPath, ErrorPath, Params: String;
  LoadedError: AnsiString;
  ResultCode: Integer;
  Started: Boolean;
begin
  Result := '';
  ScriptPath := ExpandConstant('{tmp}\') + ScriptName;
  if (ScriptName = UpdateHelper) and not FileExists(ExpandConstant('{tmp}\Request-ControlCenterExit.ps1')) then
    ExtractTemporaryFile('Request-ControlCenterExit.ps1');
  if not FileExists(ScriptPath) then ExtractTemporaryFile(ScriptName);
  ErrorPath := ExpandConstant('{tmp}\gpumates-preflight-error.txt');
  DeleteFile(ErrorPath);
  Params := '-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' +
    ScriptPath + '" -ErrorPath "' + ErrorPath + '" ' + Arguments;
  Started := Exec(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'), Params, '',
    SW_HIDE, ewWaitUntilTerminated, ResultCode);
  if Started and (ScriptName = UpdateHelper) and (ResultCode = 2) then
    Result := ConnectionsActive
  else if not Started or (ResultCode <> 0) then
  begin
    if LoadStringFromFile(ErrorPath, LoadedError) then Result := Trim(String(LoadedError));
    if Result = '' then Result := 'Setup could not complete ' + ScriptName + '. Check the Setup log.';
  end;
  DeleteFile(ErrorPath);
end;

#include "ChangeRole.iss"

function CheckInstallation(AllowInterruption: Boolean): String;
var
  Arguments: String;
begin
  Result := '';
  if (ReadInstalledRole <> PreviousRole) or
    ((PreviousRole <> '') and (CompareText(ReadStoredSetting('InstallPath'), PreviousRoot) <> 0)) then
  begin
    Result := 'The installed role or folder changed. Close this installer and run Setup again.';
    Exit;
  end;
  if PreviousRole <> '' then
  begin
    if (Pos('"', PreviousRoot) <> 0) or (Length(PreviousRoot) < 4) or
       (Copy(PreviousRoot, 2, 2) <> ':\') or
       (CompareText(ExpandFileName(PreviousRoot), PreviousRoot) <> 0) then
    begin
      Result := 'Setup cannot verify the registered GPUmates installation folder.';
      Exit;
    end;
    if ChangingRole and (RegisteredUninstaller = '') then
    begin
      Result := 'Setup cannot verify the previous uninstaller. Repair the installed role before switching.';
      Exit;
    end;
    Arguments := '-InstalledRole ' + PreviousRole + ' -InstallRoot "' + PreviousRoot + '"';
    if AllowInterruption then Arguments := Arguments + ' -AllowInterruption';
    Result := RunSetupCheck(UpdateHelper, Arguments);
    if Result <> '' then Exit;
  end;
  if ChangingRole then
  begin
    Result := CheckPreviousRole(False);
    if Result <> '' then Exit;
  end;
  if IsCoordinator then
    Result := RunSetupCheck('Test-CoordinatorInstallReady.ps1', '-CoordinatorIP "' +
      GetCoordinatorIP('') + '" -InstallRoot "' + ExpandConstant('{app}') + '"' + CoordinatorPortArguments)
  else
    Result := RunSetupCheck('Test-WorkerInstallReady.ps1', '-WorkerIP "' + GetWorkerIP('') + '"');
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  ValidationError: String;
  AllowInterruption: Boolean;
begin
  Result := '';
  if RemovalStarted then
  begin
    Result := 'The previous installation has already been changed. Close this installer and run Setup again.';
    Exit;
  end;
  if ChangingRole and (WizardSilent or not RoleChangeConfirmed) then
  begin
    Result := 'Run Setup interactively to confirm the role change.';
    Exit;
  end;
  if WizardSilent and (Trim(ExpandConstant('{param:ROLE|}')) = '') then
  begin
    Result := 'Silent setup requires /ROLE=coordinator or /ROLE=worker.';
    Exit;
  end;
  if IsWorker and WizardSilent and (GetCacheParameter = '') then
  begin
    Result := 'Silent Worker setup requires /CACHE=1 or /CACHE=0.';
    Exit;
  end;
  if IsWorker and WizardSilent and
     ((Trim(ExpandConstant('{param:COORDINATORIP|}')) = '') or
      (Trim(ExpandConstant('{param:WORKERIP|}')) = '') or
      (Trim(ExpandConstant('{param:NODENAME|}')) = '')) then
  begin
    Result := 'Silent Worker setup requires /COORDINATORIP, /WORKERIP, and /NODENAME.';
    Exit;
  end;
  if IsCoordinator and (Trim(CoordinatorPage.Values[1]) = '') then
    CoordinatorPage.Values[1] := DetectPrivateIP('');
  if not ValidateCurrentRole(ValidationError, True) then
  begin
    Result := ValidationError;
    Exit;
  end;

  // Stop the registered role only after Install and any role confirmation.
  // Permission to interrupt connections is valid for just one attempt.
  AllowInterruption := False;
  repeat
    Result := CheckInstallation(AllowInterruption);
    AllowInterruption := False;
    if Result = '' then Break;
    if Result = ConnectionsActive then
    begin
      Result := 'GPUmates has active inference or worker connections. Let jobs finish and retry Setup.';
      if WizardSilent then Exit;
      if MsgBox('GPUmates has active inference or worker connections. Stopping now may interrupt a job on this or another PC.' + #13#10#13#10 +
        'Stop GPUmates and continue the update?', mbConfirmation,
        MB_YESNO or MB_DEFBUTTON2) <> IDYES then Exit;
      AllowInterruption := True;
    end
    else
    begin
      if WizardSilent then Exit;
      if MsgBox(Result + #13#10#13#10 + 'Correct the issue, then choose Retry to check again.',
        mbError, MB_RETRYCANCEL) <> IDRETRY then Exit;
    end;
  until False;
  RefreshIdentity := IsCoordinator and ((PreviousRole <> 'coordinator') or
    (ReadStoredSetting('NodeName') <> GetNodeName('')) or
    (ReadStoredSetting('CoordinatorIP') <> GetCoordinatorIP('')));
  if ChangingRole then Result := RemovePreviousRole;
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  PowerShellExe, ScriptPath, Params: String;
  ResultCode: Integer;
begin
  if CurStep <> ssPostInstall then Exit;
  PowerShellExe := ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe');
  if IsCoordinator then
  begin
    ScriptPath := ExpandConstant('{app}\scripts\Install-Coordinator.ps1');
    Params := '-NoLogo -NoProfile -ExecutionPolicy Bypass -File "' + ScriptPath +
      '" -CoordinatorIP "' + GetCoordinatorIP('') +
      '" -NodeName "' + GetNodeName('') +
      '" -InstallRoot "' + ExpandConstant('{app}') + '"' + CoordinatorPortArguments;
    if RefreshIdentity then Params := Params + ' -RefreshIdentity';
  end
  else
  begin
    ScriptPath := ExpandConstant('{app}\scripts\Install-Worker.ps1');
    Params := '-NoLogo -NoProfile -ExecutionPolicy Bypass -File "' + ScriptPath +
      '" -CoordinatorIP "' + GetCoordinatorIP('') +
      '" -WorkerIP "' + GetWorkerIP('') +
      '" -NodeName "' + GetNodeName('') + '"';
    if IsCacheEnabled then
      Params := Params + ' -EnableCache';
  end;
  if (not Exec(PowerShellExe, Params, ExpandConstant('{app}'), SW_HIDE,
      ewWaitUntilTerminated, ResultCode)) or (ResultCode <> 0) then
    RaiseException('GPUmates ' + SelectedRole + ' configuration failed. Review Setup logging and verify the selected network identity.');
end;
