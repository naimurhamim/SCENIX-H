#ifndef MyAppVersion
  #define MyAppVersion "1.0.5"
#endif

[Setup]
AppId={{8F6D3C9A-4E21-4B7C-A915-6E4A2D1F7B05}
AppName=SCENIX-H
AppVersion={#MyAppVersion}
AppVerName=SCENIX-H v{#MyAppVersion}
AppPublisher=MD Naimur Rashid
AppPublisherURL=https://github.com/naimurhamim/SCENIX-H
AppSupportURL=https://github.com/naimurhamim/SCENIX-H/releases
AppUpdatesURL=https://github.com/naimurhamim/SCENIX-H/releases
DefaultDirName={autopf}\SCENIX-H
DefaultGroupName=SCENIX-H
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
SetupIconFile=..\..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\SCENIX-H.exe
CloseApplications=force
CloseApplicationsFilter=SCENIX-H.exe
RestartApplications=no
OutputDir=..\..\build\release_assets
OutputBaseFilename=SCENIX-H-v{#MyAppVersion}-Setup

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\SCENIX-H"; Filename: "{app}\SCENIX-H.exe"; IconFilename: "{app}\SCENIX-H.exe"
Name: "{autodesktop}\SCENIX-H"; Filename: "{app}\SCENIX-H.exe"; IconFilename: "{app}\SCENIX-H.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\SCENIX-H.exe"; Description: "{cm:LaunchProgram,SCENIX-H}"; Flags: nowait postinstall skipifsilent
Filename: "{app}\SCENIX-H.exe"; Flags: nowait skipifnotsilent
