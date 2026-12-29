#ifndef AppVersion
  #error AppVersion must be provided by Build-Installer.ps1
#endif
#ifndef PackageDirectory
  #error PackageDirectory must be provided by Build-Installer.ps1
#endif
#ifndef OutputDirectory
  #error OutputDirectory must be provided by Build-Installer.ps1
#endif

[Setup]
AppId={{62A9B547-A78D-4BCA-94AC-C6022AC592D2}
AppName=Remaining Margin Float
AppVersion={#AppVersion}
AppVerName=Remaining Margin Float v{#AppVersion}
AppPublisher=LinLey-Nancy
AppPublisherURL=https://github.com/LinLey-Nancy/Remaining-margin-float
AppSupportURL=https://github.com/LinLey-Nancy/Remaining-margin-float/issues
AppUpdatesURL=https://github.com/LinLey-Nancy/Remaining-margin-float/releases
DefaultDirName={localappdata}\Programs\Remaining Margin Float
DefaultGroupName=Remaining Margin Float
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog commandline
OutputDir={#OutputDirectory}
OutputBaseFilename=Remaining-Margin-Float-v{#AppVersion}-Setup
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
RestartApplications=no
SetupLogging=yes
Uninstallable=yes
UninstallDisplayIcon={app}\RemainingMarginFloat.exe
VersionInfoVersion={#AppVersion}.0
VersionInfoProductVersion={#AppVersion}
VersionInfoCompany=LinLey-Nancy
VersionInfoDescription=Remaining Margin Float installer
VersionInfoProductName=Remaining Margin Float
LicenseFile={#PackageDirectory}\LICENSE
InfoBeforeFile={#PackageDirectory}\PRIVACY.md

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#PackageDirectory}\RemainingMarginFloat.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#PackageDirectory}\RemainingMarginFloat.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#PackageDirectory}\README.txt"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#PackageDirectory}\LICENSE"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#PackageDirectory}\PRIVACY.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "Stop-RunningInstances.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "Stop-RunningInstances.ps1"; Flags: dontcopy

[Registry]
Root: HKCU; Subkey: "Software\RemainingMarginFloat"; ValueType: string; ValueName: "InstallLocation"; ValueData: "{app}"; Flags: uninsdeletevalue uninsdeletekeyifempty

[Icons]
Name: "{group}\Remaining Margin Float"; Filename: "{app}\RemainingMarginFloat.exe"; WorkingDir: "{app}"
Name: "{autodesktop}\Remaining Margin Float"; Filename: "{app}\RemainingMarginFloat.exe"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\RemainingMarginFloat.exe"; WorkingDir: "{app}"; Flags: nowait; Check: ShouldRestartAfterAutomaticUpdate
Filename: "{app}\RemainingMarginFloat.exe"; Description: "{cm:LaunchProgram,Remaining Margin Float}"; WorkingDir: "{app}"; Flags: nowait postinstall skipifsilent

[UninstallRun]
Filename: "{sys}\schtasks.exe"; Parameters: "/Delete /TN ""Remaining Margin Float"" /F"; Flags: runhidden; RunOnceId: "RemoveStartupTask"
Filename: "{sys}\reg.exe"; Parameters: "DELETE ""HKCU\Software\Microsoft\Windows\CurrentVersion\Run"" /v RemainingMarginFloat /f"; Flags: runhidden; RunOnceId: "RemoveStartupRegistry"

[UninstallDelete]
Type: files; Name: "{userstartup}\Remaining Margin Float.lnk"

[Code]
function IsAutomaticUpdate: Boolean;
var
  Index: Integer;
begin
  Result := False;
  for Index := 1 to ParamCount do
  begin
    if CompareText(ParamStr(Index), '/RMFAUTORESTART=1') = 0 then
    begin
      Result := True;
      Exit;
    end;
  end;
end;

procedure TerminateRemainingAppInstances;
var
  ScriptPath: String;
  TargetPath: String;
  ResultCode: Integer;
begin
  TargetPath := ExpandConstant('{app}\RemainingMarginFloat.exe');
  if not FileExists(TargetPath) then
    Exit;
  if IsUninstaller then
    { dontcopy payloads are only embedded in setup.exe; during uninstall the
      installed copy is still present at the usUninstall step. }
    ScriptPath := ExpandConstant('{app}\Stop-RunningInstances.ps1')
  else
  begin
    ExtractTemporaryFile('Stop-RunningInstances.ps1');
    ScriptPath := ExpandConstant('{tmp}\Stop-RunningInstances.ps1');
  end;
  if not FileExists(ScriptPath) then
    Exit;
  { The helper script contains Chinese comments, so it is shipped without a
    BOM: Windows PowerShell 5.1 parses UTF-8 files through the ANSI codepage
    unless the BOM is present, and the BOM it ships with would be stripped by
    some packaging paths and leave the comments unreadable. }
  Exec(
    ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
    '-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "' +
      ScriptPath + '" -TargetPath "' + TargetPath + '"',
    '',
    SW_HIDE,
    ewWaitUntilTerminated,
    ResultCode
  );
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  { The Restart Manager only closes applications with visible windows. The
    floating window hides its handle, so a running instance is never asked
    to close and keeps the payload files locked; an unattended install must
    therefore terminate it here before the file copy starts. }
  if not IsAutomaticUpdate then
    TerminateRemainingAppInstances;
  Result := '';
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  Answer: Integer;
  DataDirectory: String;
  LineBreak: String;
begin
  if CurUninstallStep = usPostUninstall then
  begin
    { Saved profiles contain encrypted API keys and the usage history, so the
      user decides. Silent uninstalls keep everything by default: an unattended
      removal must not destroy data nobody was there to confirm. }
    if UninstallSilent then
      Exit;
    DataDirectory := ExpandConstant('{localappdata}\RemainingMarginFloat');
    if not DirExists(DataDirectory) then
      Exit;
    { The line break lives in a variable: a '#' at the start of a line is
      read by the Inno Setup preprocessor as a directive, not as a string
      constant, so it must never lead a line inside a [Code] section. }
    LineBreak := #13#10;
    Answer := MsgBox(
      '是否同时删除已保存的数据？' + LineBreak + LineBreak +
      DataDirectory + LineBreak + LineBreak +
      '包含：配置与加密密钥、使用记录、花费台账、完整状态快照、运行日志。' +
      LineBreak + '选择「否」将保留这些数据。',
      mbConfirmation,
      MB_YESNO
    );
    if Answer = IDYES then
      DelTree(DataDirectory, True, True, True);
  end
  else if CurUninstallStep = usUninstall then
    TerminateRemainingAppInstances;
end;



function ShouldRestartAfterAutomaticUpdate: Boolean;
begin
  Result := IsAutomaticUpdate;
end;
