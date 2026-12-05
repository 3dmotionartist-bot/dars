; Round W: Dars for Windows installer (Inno Setup 6). Built by .github/workflows/windows.yml:
;   iscc /DAppVersion=1.0.<build> /DSourceDir=<release folder> /DOutDir=<folder> /DIconFile=<app_icon.ico> tool\dars_installer.iss
; Installs for the current user only (no administrator password), with Start menu and desktop shortcuts.
; Installing a newer Dars-Setup.exe over an old one updates it in place (same AppId).

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif

[Setup]
AppId={{6F1C2D3E-8B5A-4C7D-9E21-D4A5B0C3E7F1}
AppName=Dars
AppVersion={#AppVersion}
AppVerName=Dars {#AppVersion}
AppPublisher=Dars
AppPublisherURL=https://3dmotionartist-bot.github.io/dars/
DefaultDirName={localappdata}\Programs\Dars
DefaultGroupName=Dars
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir={#OutDir}
OutputBaseFilename=Dars-Setup
SetupIconFile={#IconFile}
UninstallDisplayIcon={app}\Dars.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; Dars may be waiting in the tray (closing its window only hides it): setup ends it to update it.
CloseApplications=force

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
#if FileExists(CompilerPath + "Languages\Arabic.isl")
Name: "arabic"; MessagesFile: "compiler:Languages\Arabic.isl"
#endif

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Dars"; Filename: "{app}\Dars.exe"
Name: "{autodesktop}\Dars"; Filename: "{app}\Dars.exe"; Tasks: desktopicon

; Batch 2: "Start Dars when the computer starts" and the Start-menu entry Windows notifications need are
; removed again when Dars is uninstalled.
[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "Dars"; Flags: uninsdeletevalue dontcreatekey

[UninstallDelete]
Type: files; Name: "{userprograms}\Dars.lnk"

[Run]
Filename: "{app}\Dars.exe"; Description: "{cm:LaunchProgram,Dars}"; Flags: nowait postinstall skipifsilent
