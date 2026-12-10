; LanDrop Windows 原生图形化安装程序脚本（Inno Setup 6）
; 通过 scripts/package_windows.ps1 传入 MyAppVersion / MySourceDir / MyOutputDir / MyIconPath

#ifndef MyAppVersion
  #define MyAppVersion "2.0.1"
#endif
#ifndef MySourceDir
  #define MySourceDir "..\desktop\build\windows\x64\runner\Release"
#endif
#ifndef MyOutputDir
  #define MyOutputDir "..\dist"
#endif
#ifndef MyIconPath
  #define MyIconPath "..\desktop\windows\runner\resources\app_icon.ico"
#endif

#define MyAppName "LanDrop"
#define MyAppPublisher "LanDrop"
#define MyAppURL "https://github.com/phdeng/LanDrop"
#define MyAppExeName "landrop_desktop.exe"

[Setup]
AppId={{8F6E2A1B-5D4C-4B8E-9C3A-1D7F6E5A4B3C}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}
AppUpdatesURL={#MyAppURL}/releases
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
OutputDir={#MyOutputDir}
OutputBaseFilename=LanDrop-{#MyAppVersion}-Windows-x64-Setup
SetupIconFile={#MyIconPath}
UninstallDisplayIcon={app}\{#MyAppExeName}
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=force
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#MySourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent
