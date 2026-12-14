#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif

[Setup]
AppId={{9CBEF73B-9D6D-4F80-A5B1-1C9D7B14A62A}
AppName=Orion
AppVersion={#AppVersion}
AppPublisher=Orion
DefaultDirName={autopf}\Orion
DefaultGroupName=Orion
DisableProgramGroupPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64
PrivilegesRequired=admin
OutputDir=..\publish
OutputBaseFilename=Orion-Windows-x64-Setup
SetupIconFile=..\Orion\Assets\orion.ico
UninstallDisplayIcon={app}\Orion.exe
WizardStyle=modern
Compression=lzma2/ultra64
SolidCompression=yes
CloseApplications=yes
RestartApplications=no

[Tasks]
Name: "desktopicon"; Description: "Create a &desktop shortcut"; GroupDescription: "Additional icons:"; Flags: unchecked

[Files]
Source: "..\publish\orion-win-{#AppVersion}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Orion"; Filename: "{app}\Orion.exe"
Name: "{autodesktop}\Orion"; Filename: "{app}\Orion.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\Orion.exe"; Description: "Launch Orion"; Flags: postinstall nowait skipifsilent
