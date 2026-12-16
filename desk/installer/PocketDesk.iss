; Builds PocketDesk-Desk-Setup.exe. From the repo root:
;   dotnet publish desk\src\Desk -c Release -r win-x64 --self-contained -p:PublishReadyToRun=true -o desk\installer\publish
;   dotnet publish desk\src\SecureKeys -c Release -r win-x64 --self-contained -o desk\installer\keys
;   ISCC desk\installer\PocketDesk.iss
#define Version "1.12.0"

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
OutputBaseFilename=PocketDesk-Desk-Setup-1.12.0
Compression=lzma2
SolidCompression=yes
UninstallDisplayIcon={app}\Desk.exe
CloseApplications=no

[Tasks]
Name: "lockkeys"; Description: "Type on the lock screen from the phone (experimental: adds a helper that runs as SYSTEM)"; Flags: unchecked

[Files]
; The whole publish folder: a WinUI app is not one file.
Source: "publish\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "task.xml"; DestDir: "{tmp}"; Flags: deleteafterinstall
; The lock screen helper runs as SYSTEM, so it goes where ordinary programs cannot change it.
Source: "keys\*"; DestDir: "{commonpf}\PocketDesk Keys"; Tasks: lockkeys; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "keys-task.xml"; DestDir: "{tmp}"; Tasks: lockkeys; Flags: deleteafterinstall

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
Filename: "{sys}\schtasks.exe"; Parameters: "/Delete /TN PocketDeskKeys /F"; Flags: runhidden; RunOnceId: "DeleteKeysTask"

[Code]
procedure Schtasks(Args: String);
var Code: Integer;
begin
  Exec(ExpandConstant('{sys}\schtasks.exe'), Args, '', SW_HIDE, ewWaitUntilTerminated, Code);
end;

procedure StopDesk;
var Code: Integer;
begin
  Schtasks('/End /TN PocketDeskKeys');
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM PocketDeskKeys.exe', '', SW_HIDE, ewWaitUntilTerminated, Code);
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

// The SYSTEM task for the lock screen helper; unticking the box on a later install removes it.
procedure RegisterKeysTask;
var Xml: AnsiString; Text, File: String;
begin
  if not WizardIsTaskSelected('lockkeys') then
  begin
    Schtasks('/Delete /TN PocketDeskKeys /F');
    exit;
  end;
  File := ExpandConstant('{tmp}\keys-task.xml');
  if not LoadStringFromFile(File, Xml) then exit;
  Text := String(Xml);
  StringChangeEx(Text, '@EXE@', ExpandConstant('{commonpf}\PocketDesk Keys\PocketDeskKeys.exe'), True);
  SaveStringToFile(File, AnsiString(Text), False);
  Schtasks('/Create /TN PocketDeskKeys /F /XML "' + File + '"');
  Schtasks('/Run /TN PocketDeskKeys');
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssInstall then StopDesk // the running copy can't be replaced
  else if CurStep = ssPostInstall then
  begin
    RegisterKeysTask;
    RegisterTask;
  end;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usUninstall then StopDesk;
end;
