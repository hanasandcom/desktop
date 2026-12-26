[Setup]
AppId=com.hanasand.desktop
AppName=Hanasand
AppVersion={#Version}
DefaultDirName={localappdata}\Programs\Hanasand
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\build
OutputBaseFilename=Hanasand-Desktop-x64
Compression=lzma2
UninstallDisplayIcon={app}\hanasand_desktop.exe
[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion
[Icons]
Name: "{userprograms}\Hanasand"; Filename: "{app}\hanasand_desktop.exe"
