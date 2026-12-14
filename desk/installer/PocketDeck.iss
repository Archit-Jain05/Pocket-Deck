; Builds PocketDeck-Desk-Setup.exe. From the repo root:
;   dotnet publish desk\src\Desk -c Release -r win-x64 --self-contained -p:PublishReadyToRun=true -o desk\installer\publish
;   ISCC desk\installer\PocketDeck.iss
#define Version "1.6.0"

[Setup]
AppId={{6E0F5C7A-2B64-4C0B-9B5D-5A1D0E7C9F31}
AppName=PocketDeck Desk
AppVersion={#Version}
AppPublisher=Archit Jain
DefaultDirName={localappdata}\PocketDeck
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=admin
UsedUserAreasWarning=no
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
LicenseFile=..\..\LICENSE
OutputDir=Output
OutputBaseFilename=PocketDeck-Desk-Setup-1.6.0
Compression=lzma2
SolidCompression=yes
UninstallDisplayIcon={app}\Desk.exe
CloseApplications=no

[Files]
; The whole publish folder: a WinUI app is not one file.
Source: "publish\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "task.xml"; DestDir: "{tmp}"; Flags: deleteafterinstall

[Icons]
; Run the log-on task: it starts Desk elevated without a prompt (a shortcut to Desk.exe would start it unelevated).
Name: "{autoprograms}\PocketDeck"; Filename: "{sys}\schtasks.exe"; Parameters: "/Run /TN PocketDeck"; IconFilename: "{app}\Desk.exe"; Flags: runminimized; Comment: "Start PocketDeck (the phone deck for this laptop)"
Name: "{autodesktop}\PocketDeck"; Filename: "{sys}\schtasks.exe"; Parameters: "/Run /TN PocketDeck"; IconFilename: "{app}\Desk.exe"; Flags: runminimized; Comment: "Start PocketDeck (the phone deck for this laptop)"

[UninstallRun]
Filename: "{sys}\schtasks.exe"; Parameters: "/Delete /TN PocketDeck /F"; Flags: runhidden; RunOnceId: "DeleteTask"

[Code]
procedure Schtasks(Args: String);
var Code: Integer;
begin
  Exec(ExpandConstant('{sys}\schtasks.exe'), Args, '', SW_HIDE, ewWaitUntilTerminated, Code);
end;

procedure StopDesk;
var Code: Integer;
begin
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM Desk.exe', '', SW_HIDE, ewWaitUntilTerminated, Code);
end;

// ponytail: written as ANSI, so a user name with non-ASCII letters would not register; switch to UTF-16 if that is ever reported.
// The log-on task: names this user and this install folder, starts Desk elevated with no prompt.
procedure RegisterTask;
var Xml: AnsiString; Text, File: String;
begin
  File := ExpandConstant('{tmp}\task.xml');
  if not LoadStringFromFile(File, Xml) then exit;
  Text := String(Xml);
  StringChangeEx(Text, '@USER@', GetComputerNameString + '\' + GetUserNameString, True);
  StringChangeEx(Text, '@EXE@', ExpandConstant('{app}\Desk.exe'), True);
  SaveStringToFile(File, AnsiString(Text), False);
  Schtasks('/Create /TN PocketDeck /F /XML "' + File + '"');
  Schtasks('/Run /TN PocketDeck');
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssInstall then StopDesk // the running copy can't be replaced
  else if CurStep = ssPostInstall then RegisterTask;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usUninstall then StopDesk;
end;
