[Setup]
AppName=GPUmates Wizard Test
AppVersion=1
PrivilegesRequired=lowest
Uninstallable=no
CreateAppDir=no
DefaultDirName={tmp}\WizardFixture
OutputDir=.
OutputBaseFilename=WizardTest
SetupLogging=yes

[Code]
const
  TestRoot = 'C:\Fixture\Old GPUmates';
var
  Scenario, OldRole: String;
  FixtureWizardSilent, Confirm, Removed, CheckedTarget, CheckedCleanup: Boolean;
  Stopped, Prompted: Boolean;

procedure Require(Value: Boolean; Detail: String);
begin
  if not Value then RaiseException('Wizard assertion failed: ' + Detail);
end;

function FixtureRegQueryStringValue(Hive: Integer; Key, Name: String; var Value: String): Boolean;
begin
  Result := (OldRole <> '') and not Removed;
  if not Result then Exit;
  case Name of
    'InstallRole': Value := OldRole;
    'InstallPath': Value := TestRoot;
    'InstallLocation': Value := TestRoot + '\';
    'UninstallString':
      if Scenario = 'invalid' then Value := '"C:\Other\unins000.exe"'
      else Value := '"' + TestRoot + '\unins000.exe"';
    'NodeName': Value := 'Test PC';
    'CoordinatorIP': Value := '192.168.7.10';
    'WorkerIP': Value := '192.168.7.22';
    'RouterPort': Value := '18080';
    'DashboardPort': Value := '18090';
    'ControlPort': Value := '18091';
  else Result := False;
  end;
end;

function FixtureRegQueryDWordValue(Hive: Integer; Key, Name: String; var Value: Cardinal): Boolean;
begin
  Value := 0;
  Result := OldRole = 'worker';
end;

function FixtureRegKeyExists(Hive: Integer; Key: String): Boolean;
begin
  Result := (OldRole <> '') and not Removed and (Pos('7C45B8B6', Key) > 0);
end;

function FixtureFileExists(Path: String): Boolean;
begin
  Result := not Removed and (Pos(TestRoot + '\unins000.', Path) = 1);
end;

function FixtureExec(Path, Params, Dir: String; Show: Integer; Wait: TExecWait; var Code: Integer): Boolean;
begin
  Require(CheckedTarget and Confirm and not Removed, 'unexpected uninstaller invocation');
  Require(Path = TestRoot + '\unins000.exe', 'unexpected executable');
  Require((Params = '/SILENT /NORESTART') and (Wait = ewWaitUntilTerminated), 'uninstaller flags');
  Result := True;
  if Scenario = 'failed' then Code := 1
  else begin Code := 0; Removed := True; end;
end;

function FixtureMsgBox(Text: String; Kind: TMsgBoxType; Buttons: Integer): Integer;
begin
  Result := IDCANCEL;
  if Kind = mbError then Exit;
  if Kind = mbInformation then Exit;
  if Buttons = (MB_YESNO or MB_DEFBUTTON2) then
  begin
    if Pos('connections', Lowercase(Text)) > 0 then
    begin
      Require(not FixtureWizardSilent and not Stopped, 'unsafe interruption prompt');
      Prompted := True;
      if Scenario = 'busy-yes' then Result := IDYES else Result := IDNO;
      Exit;
    end;
  end;
  if Kind = mbConfirmation then
    if Confirm then Result := IDYES else Result := IDNO;
end;

function FixtureSuppressibleMsgBox(Text: String; Kind: TMsgBoxType; Buttons, Default: Integer): Integer;
begin
  Result := Default;
end;

function DetectPrivateIP(const PreferredIP: String): String;
begin
  if (PreferredIP = '') or (Scenario = 'stale') then Result := '192.168.7.24'
  else Result := PreferredIP;
end;

function RunSetupCheck(const ScriptName, Args: String): String;
begin
  Result := '';
  if ScriptName = 'Stop-GPUmatesForUpdate.ps1' then
  begin
    Require((OldRole <> '') and (Scenario <> 'invalid') and not Removed, 'stop without valid installation');
    Require((Pos(TestRoot, Args) > 0) and (Pos('-InstalledRole ' + OldRole, Args) > 0), 'wrong shutdown target');
    if Scenario = 'stop-failed' then Result := 'cannot stop'
    else if Pos('busy-', Scenario) = 1 then
    begin
      if Pos('-AllowInterruption', Args) = 0 then Result := 'GPUmatesConnectionsActive'
      else begin
        Require(Prompted and (Scenario = 'busy-yes'), 'stopped live connection without consent');
        Stopped := True;
      end;
    end
    else Stopped := True;
    Exit;
  end;
  Require(Stopped or (OldRole = ''), 'preflight ran before automatic shutdown');
  if ScriptName = 'Test-GPUmatesRoleChange.ps1' then
  begin
    Require(Pos(TestRoot, Args) > 0, 'guard must check original folder');
    if Pos('-AfterRemoval', Args) > 0 then
    begin
      Require(Removed, 'cleanup verification too early');
      CheckedCleanup := True;
    end;
  end
  else if Scenario = 'blocked' then Result := 'fixture port unavailable'
  else CheckedTarget := True;
end;

// INSERT WIZARD CODE

procedure ExerciseChoices;
var
  Restart: Boolean;
  ErrorText: String;
begin
  if Scenario = 'silent' then
  begin
    Require(not FixtureInitializeSetup, 'silent role switch accepted');
    Exit;
  end;
  Require(FixtureInitializeSetup, 'initialization');
  FixtureInitializeWizard;
  Require(not FixtureShouldSkipPage(RolePage.ID), 'role choice hidden');
  if Scenario = 'fresh' then
  begin
    Require(IsCoordinator and not PreserveSettings, 'fresh default');
    FixtureCurPageChanged(CoordinatorPage.ID);
    Require((FixturePrepareToInstall(Restart) = '') and not Stopped, 'fresh setup stopped processes');
    RolePage.SelectedValueIndex := 1;
    Require(IsWorker and not ChangingRole, 'fresh worker');
    Exit;
  end;

  Require(PreserveSettings and (SelectedRole = OldRole), 'default keep');
  Require(FixtureNextButtonClick(RolePage.ID), 'accept keep');
  Require(not Stopped, 'shutdown before Install');
  if Pos('busy-', Scenario) = 1 then
  begin
    FixtureWizardSilent := Scenario = 'busy-silent';
    ErrorText := FixturePrepareToInstall(Restart);
    Require(Prompted <> FixtureWizardSilent, 'wrong busy prompt behavior');
    if Scenario = 'busy-yes' then
      Require((ErrorText = '') and Stopped and CheckedTarget, 'consented update failed')
    else Require((ErrorText <> '') and not Stopped and not CheckedTarget, 'unexpected interruption');
    Exit;
  end;
  if Scenario = 'stale' then
  begin
    Require(not FixtureShouldSkipPage(CoordinatorPage.ID), 'stale IP did not trigger review');
    Require(CoordinatorPage.Values[1] = '192.168.7.24', 'wrong suggested address');
    Exit;
  end;
  Require(FixtureShouldSkipPage(CoordinatorPage.ID) and FixtureShouldSkipPage(WorkerPage.ID)
    and FixtureShouldSkipPage(CoordinatorPortsPage.ID) and FixtureShouldSkipPage(CachePage.ID), 'keep pages');
  Require((WizardForm.DirEdit.Text = TestRoot) and (GetNodeName('') = 'Test PC'), 'custom path or name lost');
  Require(GetCoordinatorIP('') = '192.168.7.10', 'saved address lost');
  if IsWorker then
    Require((GetWorkerIP('') = '192.168.7.22') and not IsCacheEnabled and
      (GetWorkerDashboardPort('') = '18090'), 'worker settings')
  else
    Require((GetRouterPort('') = '18080') and (GetControlPort('') = '18091'), 'main settings');
  EditSettings.Checked := True;
  Require(not PreserveSettings, 'cannot edit current role');
  if IsWorker then WorkerPage.Values[1] := '192.168.7.35'
  else CoordinatorPage.Values[1] := '192.168.7.35';
  EditSettings.Checked := False;
  Require(FixtureNextButtonClick(RolePage.ID) and (GetCoordinatorIP('') = '192.168.7.10'),
    'Back then Keep should discard unsaved edits');
  if (Scenario = 'coordinator') or (Scenario = 'worker') then
  begin
    Require(FixtureNextButtonClick(wpReady), 'ordinary update required confirmation');
    Require(FixturePrepareToInstall(Restart) = '', 'ordinary update blocked');
    Require(CheckedTarget and not Removed and not RefreshIdentity, 'ordinary update changed role or identity');
    CheckedTarget := False;
    Stopped := False;
  end;
  RolePage.SelectedValueIndex := 1;
  Require(FixtureNextButtonClick(RolePage.ID) and ChangingRole, 'role switch');
  Require(WizardForm.DirEdit.Text = RoleDefaultDirectory(SelectedRole), 'new role directory');
  if OldRole = 'coordinator' then
  begin
    Require(IsWorker and not FixtureShouldSkipPage(WorkerPage.ID), 'worker form');
    Require(GetCoordinatorIP('') = '', 'old main IP reused as remote main');
    FixtureCurPageChanged(WorkerPage.ID);
    WorkerPage.Values[1] := '192.168.7.24';
    Require(not ValidateCurrentRole(ErrorText, True), 'self as worker');
    WorkerPage.Values[1] := '192.168.7.2';
  end
  else
  begin
    Require(IsCoordinator and not FixtureShouldSkipPage(CoordinatorPage.ID), 'main form');
    FixtureCurPageChanged(CoordinatorPage.ID);
    Require(GetCoordinatorIP('') = '192.168.7.24', 'old remote IP reused');
  end;
  Require(not FixtureNextButtonClick(wpReady), 'confirmation declined');
  Require((FixturePrepareToInstall(Restart) <> '') and not Removed and not Stopped, 'stopped without confirmation');
  Confirm := True;
  Require(FixtureNextButtonClick(wpReady), 'cannot confirm');
  ErrorText := FixturePrepareToInstall(Restart);
  if (Scenario = 'invalid') or (Scenario = 'blocked') or (Scenario = 'failed') or (Scenario = 'stop-failed') then
    Require((ErrorText <> '') and not Removed and not CheckedCleanup, 'unsafe continuation')
  else
  begin
    Require((ErrorText = '') and Removed and CheckedCleanup, 'switch failed: ' + ErrorText);
    Require(RefreshIdentity = (OldRole = 'worker'), 'returning coordinator identity');
    Require(FixturePrepareToInstall(Restart) <> '', 'repeated removal');
  end;
end;

procedure InitializeWizard;
begin
  Scenario := ExpandConstant('{param:SCENARIO|}');
  OldRole := 'coordinator';
  if Scenario = 'worker' then OldRole := 'worker';
  if Scenario = 'fresh' then OldRole := '';
  FixtureWizardSilent := Scenario = 'silent';
  ExerciseChoices;
  Log('Passed fixture ' + Scenario);
end;
