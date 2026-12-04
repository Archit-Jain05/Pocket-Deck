; Builds PocketDeck-Desk-Setup.exe. From the repo root:
;   dotnet publish desk\src\Desk -c Release -r win-x64 --self-contained -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:PublishReadyToRun=true -o desk\installer\publish
;   ISCC desk\installer\PocketDeck.iss
#define Version "1.0.0"

[Setup]
AppId={{6E0F5C7A-2B64-4C0B-9B5D-5A1D0E7C9F31}
AppName=PocketDeck Desk
AppVersion={#Version}
AppPublisher=Archit Jain
DefaultDirName={localappdata}\PocketDeck
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
LicenseFile=..\..\LICENSE
OutputDir=Output
OutputBaseFilename=PocketDeck-Desk-Setup
Compression=lzma2
SolidCompression=yes
UninstallDisplayIcon={app}\Desk.exe
CloseApplications=no

[Files]
Source: "publish\Desk.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "Register.ps1"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
; Run the log-on task: it starts Desk elevated without a prompt (a shortcut to Desk.exe would start it unelevated).
Name: "{autoprograms}\PocketDeck"; Filename: "{sys}\schtasks.exe"; Parameters: "/Run /TN PocketDeck"; IconFilename: "{app}\Desk.exe"; Flags: runminimized; Comment: "Start PocketDeck (the phone deck for this laptop)"
Name: "{autodesktop}\PocketDeck"; Filename: "{sys}\schtasks.exe"; Parameters: "/Run /TN PocketDeck"; IconFilename: "{app}\Desk.exe"; Flags: runminimized; Comment: "Start PocketDeck (the phone deck for this laptop)"

[Run]
Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File ""{app}\Register.ps1"" -Exe ""{app}\Desk.exe"" -User ""{code:User}"""; Flags: runhidden waituntilterminated; StatusMsg: "Setting PocketDeck to start at log-on…"
Filename: "{sys}\schtasks.exe"; Parameters: "/Run /TN PocketDeck"; Flags: runhidden nowait; Description: "Start PocketDeck now"

[UninstallRun]
Filename: "{sys}\schtasks.exe"; Parameters: "/Delete /TN PocketDeck /F"; Flags: runhidden; RunOnceId: "DeleteTask"

[Code]
function User(Param: String): String;
begin
  Result := GetUserNameString;
end;

procedure StopDesk;
var Code: Integer;
begin
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM Desk.exe', '', SW_HIDE, ewWaitUntilTerminated, Code);
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssInstall then StopDesk; // the running copy can't be replaced
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usUninstall then StopDesk;
end;
