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
[Registry]
Root: HKCU; Subkey: "Software\Classes\hanasand"; ValueType: string; ValueName: ""; ValueData: "URL:Hanasand sign-in"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\hanasand"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\hanasand\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\hanasand_desktop.exe"" ""%1"""
Root: HKCU; Subkey: "Software\Classes\hanasand-desktop"; ValueType: string; ValueName: ""; ValueData: "URL:Hanasand Desktop sign-in"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\hanasand-desktop"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\hanasand-desktop\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\hanasand_desktop.exe"" ""%1"""
