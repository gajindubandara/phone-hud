; HUD's installer (Inno Setup 6), built by scripts\build-agent.ps1 -> dist\HUD-Setup-<version>.exe (SETUP §3-4).
; Does what install-agent.ps1 does, for this Windows user (no admin for the files): copies HUD to
; %LOCALAPPDATA%\HUD\app, adds the firewall rules (one admin prompt, skipped when they are already right), puts HUD
; in Startup and the Start menu, and starts it. It also adds "HUD" to Windows' Apps list, to uninstall.
; Settings, layout and paired phones (%APPDATA%\HUD) are kept on update; the uninstaller asks before deleting them.
; ISCC is given: /DAppVersion=<x.y.z> /DHudDir=<dist\agent\HUD> /DIcon=<hud.ico> /DOutDir=<dist>

#ifndef AppVersion
  #error Pass /DAppVersion
#endif

[Setup]
AppId={{6F3B8E21-4C7A-4D59-9E0B-2A51C7D84F10}
AppName=HUD
AppVersion={#AppVersion}
AppVerName=HUD {#AppVersion}
AppPublisher=HUD
VersionInfoVersion={#AppVersion}
DefaultDirName={localappdata}\HUD\app
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableReadyPage=yes
PrivilegesRequired=lowest
OutputDir={#OutDir}
OutputBaseFilename=HUD-Setup-{#AppVersion}
SetupIconFile={#Icon}
UninstallDisplayIcon={app}\HUD.exe
UninstallDisplayName=HUD
Compression=lzma2/max
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
WizardStyle=modern
CloseApplications=no
DirExistsWarning=no
UsedUserAreasWarning=no

[InstallDelete]
; An update replaces the program files whole, so no file of an older version stays behind (adb in tools\ is kept).
Type: filesandordirs; Name: "{app}\_internal"

[Tasks]
Name: "usb"; Description: "USB cable support: download adb (Android platform-tools, 8 MB) from Google. By choosing it you accept the Android SDK terms at developer.android.com/studio/terms"

[Files]
Source: "{#HudDir}\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion
Source: "hud-tools.ps1"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{userstartup}\HUD"; Filename: "{app}\HUD.exe"; WorkingDir: "{app}"; Comment: "HUD: desk panel agent for the phone"
Name: "{userprograms}\HUD"; Filename: "{app}\HUD.exe"; WorkingDir: "{app}"; Comment: "HUD: desk panel agent for the phone"

[Run]
Filename: "{app}\HUD.exe"; WorkingDir: "{app}"; Description: "Start HUD now"; Flags: nowait postinstall

[UninstallDelete]
Type: filesandordirs; Name: "{app}"

[Code]
const
  { Android platform-tools for Windows, pinned: the SHA-256 is checked before anything is used (SECURITY §8). }
  PlatformToolsUrl = 'https://dl.google.com/android/repository/platform-tools_r37.0.4-win.zip';
  PlatformToolsSha256 = '03970b47fa3fa4115287c1ed1a47226bbee4d7af467abf42b31ddcdbac02722a';

function PowerShell(): String;
begin
  Result := ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe');
end;

{ Runs hud-tools.ps1 (SETUP §4). Elevated: with Windows' admin prompt (the firewall only). }
function Tools(Script, Action: String; Elevated: Boolean): Integer;
var
  Params: String;
  Code: Integer;
begin
  Params := '-NoProfile -ExecutionPolicy Bypass -File "' + Script + '" -Action ' + Action +
    ' -App "' + ExpandConstant('{app}') + '"';
  if Action = 'AdbFromZip' then
    Params := Params + ' -Zip "' + ExpandConstant('{tmp}\platform-tools.zip') + '"';
  if Elevated then begin
    if not ShellExec('runas', PowerShell(), Params, '', SW_HIDE, ewWaitUntilTerminated, Code) then
      Code := -1;
  end else begin
    if not Exec(PowerShell(), Params, '', SW_HIDE, ewWaitUntilTerminated, Code) then
      Code := -1;
  end;
  Result := Code;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  { Stop a running HUD (and its adb) so its files can be replaced. }
  ExtractTemporaryFile('hud-tools.ps1');
  Tools(ExpandConstant('{tmp}\hud-tools.ps1'), 'Stop', False);
  Result := '';
end;

{ adb for the USB cable: downloaded from Google (not shipped with HUD), only when the user chose USB support. }
procedure GetAdb(Script: String);
var
  Adb: String;
begin
  Adb := ExpandConstant('{app}\tools\adb');
  if not WizardIsTaskSelected('usb') then begin
    DelTree(ExpandConstant('{app}\tools'), True, True, True);
    exit;
  end;
  if FileExists(Adb + '\adb.exe') then
    exit;  { kept from an earlier install }
  WizardForm.StatusLabel.Caption := 'Downloading adb from Google...';
  try
    DownloadTemporaryFile(PlatformToolsUrl, 'platform-tools.zip', PlatformToolsSha256, nil);
    if Tools(Script, 'AdbFromZip', False) <> 0 then
      RaiseException('could not unpack it');
  except
    SuppressibleMsgBox('adb could not be downloaded (' + GetExceptionMessage + '). HUD works over Wi-Fi; for the ' +
      'USB cable, run the installer again later or install Android platform-tools.', mbInformation, MB_OK, IDOK);
  end;
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  Script: String;
begin
  if CurStep = ssPostInstall then begin
    GetAdb(ExpandConstant('{app}\hud-tools.ps1'));
    { The firewall rules for Private networks (SECURITY §9): an admin prompt only when they are missing or wrong. }
    Script := ExpandConstant('{app}\hud-tools.ps1');
    if Tools(Script, 'FirewallCheck', False) <> 0 then begin
      WizardForm.StatusLabel.Caption := 'Adding the firewall rules (Windows asks for permission)...';
      if Tools(Script, 'FirewallAdd', True) <> 0 then
        SuppressibleMsgBox('The firewall rules were not added, so phones can only connect by USB cable. ' +
          'Run the installer again to add them.', mbInformation, MB_OK, IDOK);
    end;
  end;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  Script, Data: String;
begin
  if CurUninstallStep = usUninstall then begin
    Script := ExpandConstant('{app}\hud-tools.ps1');
    Tools(Script, 'Stop', False);
    Tools(Script, 'FirewallRemove', True);
  end;
  if CurUninstallStep = usPostUninstall then begin
    Data := ExpandConstant('{userappdata}\HUD');
    { A silent uninstall (/SUPPRESSMSGBOXES) must keep them: the answer is No unless someone clicks Yes. }
    if DirExists(Data) and (SuppressibleMsgBox('Also delete HUD''s settings, screens and paired phones (' + Data + ')?',
        mbConfirmation, MB_YESNO or MB_DEFBUTTON2, IDNO) = IDYES) then
      DelTree(Data, True, True, True);
    DelTree(ExpandConstant('{localappdata}\HUD'), True, True, True);
  end;
end;
