; M8.2: Windows installer for SPIN ARENA, built by build_installer.py with
; Inno Setup 7. Defines passed on the command line:
;   AppVersion  e.g. 8.2
;   SourceDir   the packaged game folder (SPIN-ARENA-M8.2-Win64)
;   OutputDir   where the setup program is written
;   OutputName  the setup file name without .exe
;
; Installs for the current user only (no administrator rights) into
; %LOCALAPPDATA%\Programs\SPIN ARENA. Saves live in
; %APPDATA%\Godot\app_userdata\SPIN ARENA and are never touched.

#ifndef AppVersion
  #error AppVersion is required
#endif

[Setup]
; Keep this id across versions so a new setup upgrades the old installation.
AppId={{3986C7AB-AB5C-4CFF-B25D-0B49ACD6C9F6}
AppName=SPIN ARENA
AppVersion={#AppVersion}
AppVerName=SPIN ARENA M{#AppVersion}
AppPublisher=SPIN ARENA
VersionInfoVersion={#AppVersion}
VersionInfoProductName=SPIN ARENA
VersionInfoDescription=SPIN ARENA Setup
DefaultDirName={autopf}\SPIN ARENA
DefaultGroupName=SPIN ARENA
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
OutputDir={#OutputDir}
OutputBaseFilename={#OutputName}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
UninstallDisplayName=SPIN ARENA
UninstallDisplayIcon={app}\SPIN-ARENA.exe
CloseApplications=yes
RestartApplications=no
ShowLanguageDialog=no

[Languages]
Name: "zh_tw"; MessagesFile: "compiler:Languages\ChineseTraditional.isl"

[CustomMessages]
zh_tw.DesktopIcon=建立桌面捷徑
zh_tw.Shortcuts=捷徑：
zh_tw.LaunchGame=啟動 SPIN ARENA
zh_tw.OpenManual=開啟操作手冊
zh_tw.ManualName=SPIN ARENA 操作手冊
zh_tw.KeepSaves=生涯進度、設定與精彩回放存放在 %APPDATA%\Godot\app_userdata\SPIN ARENA，解除安裝時會保留。若要一併刪除，請手動刪除該資料夾。

[Tasks]
Name: "desktopicon"; Description: "{cm:DesktopIcon}"; GroupDescription: "{cm:Shortcuts}"

[Files]
Source: "{#SourceDir}\*"; Excludes: "SHA256SUMS.txt"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\SPIN ARENA"; Filename: "{app}\SPIN-ARENA.exe"; WorkingDir: "{app}"
Name: "{autoprograms}\{cm:ManualName}"; Filename: "{app}\README.txt"
Name: "{autodesktop}\SPIN ARENA"; Filename: "{app}\SPIN-ARENA.exe"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\SPIN-ARENA.exe"; Description: "{cm:LaunchGame}"; WorkingDir: "{app}"; Flags: nowait postinstall skipifsilent
Filename: "{app}\README.txt"; Description: "{cm:OpenManual}"; Flags: postinstall shellexec skipifsilent unchecked

[Code]
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if (CurUninstallStep = usPostUninstall) and not UninstallSilent then
    MsgBox(CustomMessage('KeepSaves'), mbInformation, MB_OK);
end;
