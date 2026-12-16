; Builds PocketDesk-Desk-Setup.exe. From the repo root:
;   dotnet publish desk\src\Desk -c Release -r win-x64 --self-contained -p:PublishReadyToRun=true -o desk\installer\publish
;   ISCC desk\installer\PocketDesk.iss
#define Version "1.11.0"

[Setup]
AppId={{6E0F5C7A-2B64-4C0B-9B5D-5A1D0E7C9F31}
AppName=PocketDesk Desk
AppVersion={#Version}
AppPublisher=Archit Jain
DefaultDirName={localappdata}\PocketDesk
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=admin
UsedUserAreasWarning=no
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
LicenseFile=..\..\LICENSE
OutputDir=Output
OutputBaseFilename=PocketDesk-Desk-Setup-1.11.0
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
Name: "{autoprograms}\PocketDesk"; Filename: "{sys}\schtasks.exe"; Parameters: "/Run /TN PocketDesk"; IconFilename: "{app}\Desk.exe"; Flags: runminimized; Comment: "Start PocketDesk (the phone deck for this laptop)"
Name: "{autodesktop}\PocketDesk"; Filename: "{sys}\schtasks.exe"; Parameters: "/Run /TN PocketDesk"; IconFilename: "{app}\Desk.exe"; Flags: runminimized; Comment: "Start PocketDesk (the phone deck for this laptop)"

[InstallDelete]
; From when it was called PocketDeck: shortcuts that would start a task that is gone.
Type: files; Name: "{autoprograms}\PocketDeck.lnk"
Type: files; Name: "{autodesktop}\PocketDeck.lnk"

[UninstallRun]
Filename: "{sys}\schtasks.exe"; Parameters: "/Delete /TN PocketDesk /F"; Flags: runhidden; RunOnceId: "DeleteTask"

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
  Schtasks('/Delete /TN PocketDeck /F'); // the old name
  Schtasks('/Create /TN PocketDesk /F /XML "' + File + '"');
  Schtasks('/Run /TN PocketDesk');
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
