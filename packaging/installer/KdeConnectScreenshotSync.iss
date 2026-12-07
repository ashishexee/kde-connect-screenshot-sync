; KDE Connect Screenshot Sync installer
; Requires Inno Setup 6.

#define MyAppName "KDE Connect Screenshot Sync"
#define MyAppVersion GetEnv("APP_VERSION")
#if MyAppVersion == ""
  #define MyAppVersion "0.1.0"
#endif
#define MyAppPublisher "ashishexee"
#define MyAppURL "https://github.com/ashishexee/kde-connect-screenshot-sync"
#define MyAppExeName "KdeScreenshotSyncTray.vbs"

[Setup]
AppId={{669D9A31-541D-4D61-8CB5-68F2F5E25548}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}
AppUpdatesURL={#MyAppURL}/releases
DefaultDirName={localappdata}\KdeScreenshotSync
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\..\artifacts
OutputBaseFilename=KdeConnectScreenshotSync-Setup-{#MyAppVersion}
SetupIconFile=..\..\assets\icon.ico
UninstallDisplayIcon={app}\assets\icon.ico
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=no
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Files]
Source: "..\..\src\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "..\..\assets\icon.ico"; DestDir: "{app}\assets"; Flags: ignoreversion
Source: "..\..\README.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\LICENSE"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\CHANGELOG.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\docs\*"; DestDir: "{app}\docs"; Flags: ignoreversion recursesubdirs createallsubdirs

[Run]
Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\Install-KdeScreenshotSync.ps1"""; Flags: runhidden waituntilterminated; StatusMsg: "Registering KDE Screenshot Sync..."

[UninstallRun]
Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\Uninstall-KdeScreenshotSync.ps1"""; Flags: runhidden waituntilterminated; RunOnceId: "RemoveKdeScreenshotSync"

[UninstallDelete]
Type: filesandordirs; Name: "{app}"

[Code]
function InitializeSetup(): Boolean;
begin
  if not FileExists(ExpandConstant('{pf}\KDE Connect\bin\kdeconnect-cli.exe')) then
  begin
    MsgBox('KDE Connect for Windows was not found.' + #13#10 + #13#10 +
           'Install KDE Connect, pair your device, and then run this installer again.' + #13#10 + #13#10 +
           'Download: https://kdeconnect.kde.org/', mbError, MB_OK);
    Result := False;
  end
  else
    Result := True;
end;
