// The existing unified uninstaller owns its shortcuts, binaries, role-specific
// cleanup and uninstall log. Use only its registered local EXE, never an
// arbitrary command line or an uninstaller from another installation.
function RegisteredUninstaller: String;
var
  Location, Command, FileName, Expected: String;
  I: Integer;
begin
  Result := '';
  if (Length(PreviousRoot) < 4) or (Copy(PreviousRoot, 2, 2) <> ':\') or
     (Pos('"', PreviousRoot) > 0) or (CompareText(ExpandFileName(PreviousRoot), PreviousRoot) <> 0) then Exit;
  if not RegQueryStringValue(HKLM64, UninstallKey, 'InstallLocation', Location) or
     (CompareText(RemoveBackslashUnlessRoot(Location), PreviousRoot) <> 0) then Exit;
  if not RegQueryStringValue(HKLM64, UninstallKey, 'UninstallString', Command) then Exit;
  Command := RemoveQuotes(Trim(Command));
  FileName := Lowercase(ExtractFileName(Command));
  if (Length(FileName) <> 12) or (Copy(FileName, 1, 5) <> 'unins') or
     (Copy(FileName, 9, 4) <> '.exe') then Exit;
  for I := 6 to 8 do
    if (FileName[I] < '0') or (FileName[I] > '9') then Exit;
  Expected := AddBackslash(PreviousRoot) + FileName;
  if (CompareText(Command, Expected) <> 0) or not FileExists(Expected) or
     not FileExists(ChangeFileExt(Expected, '.dat')) then Exit;
  Result := Expected;
end;

function CheckPreviousRole(AfterRemoval: Boolean): String;
var
  Args: String;
begin
  Args := '-InstalledRole ' + PreviousRole + ' -InstallRoot "' + PreviousRoot + '"';
  if AfterRemoval then Args := Args + ' -AfterRemoval'
  else if RegisteredUninstaller = '' then
  begin
    Result := 'Setup cannot verify the installed GPUmates uninstaller. Repair the current role or uninstall GPUmates in Windows Settings first.';
    Exit;
  end;
  Result := RunSetupCheck('Test-GPUmatesRoleChange.ps1', Args);
end;

function RemovePreviousRole: String;
var
  Uninstaller: String;
  Code, I: Integer;
begin
  Result := 'Setup could not verify the original role. Close Setup and try again.';
  if WizardSilent or not RoleChangeConfirmed or RemovalStarted or not ChangingRole then Exit;
  Uninstaller := RegisteredUninstaller;
  if (Uninstaller = '') or (ReadInstalledRole <> PreviousRole) then Exit;
  RemovalStarted := True;
  Log('Removing the previous GPUmates role after confirmation and preflight.');
  if not Exec(Uninstaller, '/SILENT /NORESTART', PreviousRoot,
    SW_SHOWNORMAL, ewWaitUntilTerminated, Code) or (Code <> 0) then
  begin
    Result := 'Removing the old GPUmates role failed or was cancelled. Check Installed apps, then run Setup again.';
    Exit;
  end;
  // Inno's temporary uninstaller can still be deleting the original EXE.
  for I := 1 to 100 do
  begin
    if not FileExists(Uninstaller) and not RegKeyExists(HKLM64, UninstallKey) then Break;
    Sleep(100);
  end;
  if FileExists(Uninstaller) or RegKeyExists(HKLM64, UninstallKey) then
  begin
    Result := 'Removal of the previous GPUmates installation is incomplete. Restart Windows and run Setup again.';
    Exit;
  end;
  Result := CheckPreviousRole(True);
end;
