; z++ installer: one setup exe for Windows x64 and Windows on Arm.
; Build with scripts\build-installer.ps1, which passes the version, both exes, and signing.
; The installer asks "only for me" (no admin rights, %LOCALAPPDATA%\Programs\z++) or
; "for all users" (Program Files), and the uninstaller in Settings > Apps removes everything
; it added. Settings in HKCU\Software\z++ and backups in %LOCALAPPDATA%\z++ are kept.

#ifndef AppVersion
  #error Pass /DAppVersion=x.y.z (scripts\build-installer.ps1 does this)
#endif
#ifndef ExeX64
  #error Pass /DExeX64=path\to\x64\zpp.exe
#endif
#ifndef ExeArm64
  #error Pass /DExeArm64=path\to\arm64\zpp.exe
#endif
#ifndef Publisher
  #define Publisher "Zain Naboulsi"
#endif
#ifndef OutputDir
  #define OutputDir "..\target\installer"
#endif

#define AppName "z++"
#define ProgId "zpp.file"
#define RepoUrl "https://github.com/suspicious-cow/z-plus-plus"

[Setup]
; Never change AppId: Windows uses it to find the installed copy for upgrades and removal.
AppId={{BC361FD4-1632-48CE-90C8-0E4E48E02EC1}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#Publisher}
AppPublisherURL={#RepoUrl}
AppSupportURL={#RepoUrl}/issues
AppUpdatesURL={#RepoUrl}/releases
AppCopyright=Copyright 2026 {#Publisher}. Apache License 2.0.
VersionInfoVersion={#AppVersion}
VersionInfoProductName={#AppName}
VersionInfoDescription={#AppName} setup
DefaultDirName={autopf}\{#AppName}
DisableProgramGroupPage=yes
DisableDirPage=no
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog commandline
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763
LicenseFile=..\LICENSE
SetupIconFile=..\assets\zpp.ico
UninstallDisplayIcon={app}\zpp.exe
UninstallDisplayName={#AppName}
WizardStyle=modern
ChangesAssociations=yes
CloseApplications=yes
RestartApplications=no
OutputDir={#OutputDir}
OutputBaseFilename=zpp-{#AppVersion}-setup
Compression=lzma2/max
SolidCompression=yes
#ifdef Sign
SignTool=zppsign
SignedUninstaller=yes
#endif

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "contextmenu"; Description: "Add ""Edit with z++"" to the right-click menu for every file"
Name: "defaults"; Description: "Make z++ the default for text and code file types that have no default app yet"
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#ExeArm64}"; DestDir: "{app}"; DestName: "zpp.exe"; Check: IsArm64; Flags: ignoreversion
Source: "{#ExeX64}"; DestDir: "{app}"; DestName: "zpp.exe"; Check: not IsArm64; Flags: ignoreversion
Source: "..\LICENSE"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\NOTICE"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\README.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\fonts\licenses\*"; DestDir: "{app}\font-licenses"; Flags: ignoreversion

[InstallDelete]
; Left by the older install.ps1 install in the same folder.
Type: files; Name: "{app}\uninstall.ps1"

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\zpp.exe"; Comment: "z++ text editor"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\zpp.exe"; Tasks: desktopicon

[Registry]
; "Open with" entry and the name Windows shows for z++.
Root: HKA; Subkey: "Software\Classes\Applications\zpp.exe"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\Applications\zpp.exe"; ValueType: string; ValueName: "FriendlyAppName"; ValueData: "{#AppName}"
Root: HKA; Subkey: "Software\Classes\Applications\zpp.exe\DefaultIcon"; ValueType: string; ValueData: """{app}\zpp.exe"",0"
Root: HKA; Subkey: "Software\Classes\Applications\zpp.exe\shell\open\command"; ValueType: string; ValueData: """{app}\zpp.exe"" ""%1"""
; zpp in Win+R and from any shell.
Root: HKA; Subkey: "Software\Microsoft\Windows\CurrentVersion\App Paths\zpp.exe"; ValueType: string; ValueData: "{app}\zpp.exe"; Flags: uninsdeletekey
; The file type z++ opens files as.
Root: HKA; Subkey: "Software\Classes\{#ProgId}"; ValueType: string; ValueData: "Text file (z++)"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\{#ProgId}"; ValueType: string; ValueName: "FriendlyTypeName"; ValueData: "Text file (z++)"
Root: HKA; Subkey: "Software\Classes\{#ProgId}\DefaultIcon"; ValueType: string; ValueData: """{app}\zpp.exe"",0"
Root: HKA; Subkey: "Software\Classes\{#ProgId}\shell\open\command"; ValueType: string; ValueData: """{app}\zpp.exe"" ""%1"""
; Settings > Apps > Default apps lists z++ through these.
Root: HKA; Subkey: "Software\z++\Capabilities"; ValueType: string; ValueName: "ApplicationName"; ValueData: "{#AppName}"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\z++\Capabilities"; ValueType: string; ValueName: "ApplicationDescription"; ValueData: "A small, fast plain text editor."
Root: HKA; Subkey: "Software\z++\Capabilities"; ValueType: string; ValueName: "ApplicationIcon"; ValueData: """{app}\zpp.exe"",0"
Root: HKA; Subkey: "Software\RegisteredApplications"; ValueType: string; ValueName: "{#AppName}"; ValueData: "Software\z++\Capabilities"; Flags: uninsdeletevalue
Root: HKA; Subkey: "Software\z++\Install"; Flags: uninsdeletekey
; Edit with z++ on the right-click menu.
Root: HKA; Subkey: "Software\Classes\*\shell\zpp"; ValueType: string; ValueData: "Edit with z++"; Tasks: contextmenu; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\*\shell\zpp"; ValueType: string; ValueName: "Icon"; ValueData: """{app}\zpp.exe"",0"; Tasks: contextmenu
Root: HKA; Subkey: "Software\Classes\*\shell\zpp\command"; ValueType: string; ValueData: """{app}\zpp.exe"" ""%1"""; Tasks: contextmenu

[Run]
Filename: "{app}\zpp.exe"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent

[Code]
const
  PROG_ID = '{#ProgId}';
  INSTALL_KEY = 'Software\z++\Install';
  FILE_EXTS_KEY = 'Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\';
  OLD_UNINSTALL_KEY = 'Software\Microsoft\Windows\CurrentVersion\Uninstall\z++';
  { The types Windows Notepad and Notepad++ open, plus a few common text formats. Same list as scripts\install.ps1. }
  TEXT_TYPES = '.as .asp .aspx .bash .bat .bsh .c .cc .cfg .cmd .conf .cpp .cs .css .csv .cxx .f .f2k .f90 .f95 .for .gitignore .h .hh .hpp .hta .htm .html .hxx .inc .inf .ini .java .js .jsm .json .jsp .kml .log .lua .m .mak .manifest .md .mjs .mm .mx .nfo .nsh .nsi .pas .php .php3 .php4 .php5 .phps .phpt .phtml .pl .pm .pp .props .ps1 .psd1 .psm1 .py .rc .rs .scp .sh .shtm .shtml .sql .tex .toml .ts .txt .vb .vbs .vcproj .vcxproj .vsprops .wtx .xaml .xht .xhtml .xml .xsml .xul .yaml .yml';

function NextType(var Rest: String): String;
var
  P: Integer;
begin
  Rest := Trim(Rest);
  P := Pos(' ', Rest);
  if P = 0 then begin
    Result := Rest;
    Rest := '';
  end else begin
    Result := Copy(Rest, 1, P - 1);
    Rest := Copy(Rest, P + 1, Length(Rest));
  end;
end;

{ True when nothing opens this type by default yet (or z++ already does). Types that have a
  default belong to the user, who switches them in Settings > Apps > Default apps. }
function IsClaimable(Ext: String): Boolean;
var
  Current: String;
begin
  Result := False;
  if RegValueExists(HKCU, FILE_EXTS_KEY + Ext + '\UserChoice', 'ProgId') then exit;
  if RegValueExists(HKCU, FILE_EXTS_KEY + Ext + '\UserChoiceLatest', 'ProgId') then exit;
  if RegQueryStringValue(HKCR, Ext, '', Current) and (Current <> '') and (Current <> PROG_ID) then exit;
  Result := True;
end;

procedure RegisterFileTypes;
var
  Rest, Ext, Claimed: String;
begin
  Rest := TEXT_TYPES;
  Claimed := '';
  while Rest <> '' do begin
    Ext := NextType(Rest);
    RegWriteStringValue(HKA, 'Software\Classes\Applications\zpp.exe\SupportedTypes', Ext, '');
    RegWriteStringValue(HKA, 'Software\Classes\' + Ext + '\OpenWithProgids', PROG_ID, '');
    RegWriteStringValue(HKA, 'Software\z++\Capabilities\FileAssociations', Ext, PROG_ID);
    if WizardIsTaskSelected('defaults') and IsClaimable(Ext) then begin
      RegWriteStringValue(HKA, 'Software\Classes\' + Ext, '', PROG_ID);
      Claimed := Claimed + Ext + ' ';
    end;
  end;
  RegWriteStringValue(HKA, INSTALL_KEY, 'ClaimedTypes', Trim(Claimed));
end;

{ Gives back only what z++ took: a type is reset only if it still opens with z++. }
procedure UnregisterFileTypes;
var
  Rest, Ext, Current: String;
begin
  if RegQueryStringValue(HKA, INSTALL_KEY, 'ClaimedTypes', Rest) then
    while Rest <> '' do begin
      Ext := NextType(Rest);
      if RegQueryStringValue(HKA, 'Software\Classes\' + Ext, '', Current) and (Current = PROG_ID) then
        RegDeleteValue(HKA, 'Software\Classes\' + Ext, '');
    end;
  Rest := TEXT_TYPES;
  while Rest <> '' do
    RegDeleteValue(HKA, 'Software\Classes\' + NextType(Rest) + '\OpenWithProgids', PROG_ID);
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssInstall then
    { An install.ps1 install left its own Settings > Apps entry; this installer's replaces it. }
    RegDeleteKeyIncludingSubkeys(HKCU, OLD_UNINSTALL_KEY);
  if CurStep = ssPostInstall then
    RegisterFileTypes;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usUninstall then
    UnregisterFileTypes;
end;
