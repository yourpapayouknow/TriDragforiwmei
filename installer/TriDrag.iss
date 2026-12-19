#define AppVersion "1.0.1"
#define AppExe "tridragforiwmei.exe"

[Setup]
AppId=TriDragForIwmei
AppName=TriDragForIwmei
AppVersion={#AppVersion}
AppPublisher=iwmei
DefaultDirName={localappdata}\Programs\TriDragForIwmei
DisableDirPage=no
DisableProgramGroupPage=yes
WizardStyle=modern
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
ShowLanguageDialog=yes
SetupIconFile=..\assets\icon.ico
UninstallDisplayIcon={app}\{#AppExe}
AppMutex=Local\TriDragForIwmeiSingleInstance,Global\TriDragForIwmeiSingleInstance
CloseApplications=yes
RestartApplications=no
OutputDir=..\target\installer
OutputBaseFilename=TriDragforiwmei-Setup-{#AppVersion}-x64

[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "zh"; MessagesFile: "{#ChineseMessages}"

[CustomMessages]
en.StartupSyncFailed=The saved sign-in setting could not be updated. Open TriDrag and toggle Start at sign-in to apply it.
zh.StartupSyncFailed=无法应用已保存的登录启动设置。请打开 TriDrag，在托盘菜单里切换「登录后启动」。
en.LegacyCleanupFailed=The old TriDrag logon task could not be removed with this account. Ask the computer administrator to review the TriDragForIwmeiStartup task in Task Scheduler.
zh.LegacyCleanupFailed=当前账户无法清除旧版 TriDrag 登录任务。请让电脑管理员在任务计划程序中核对 TriDragForIwmeiStartup 后处理。
en.PathTooLong=Please choose a shorter install directory so Windows can start TriDrag at sign-in.
zh.PathTooLong=安装路径太长，Windows 无法用它登录启动，请选择较短的路径。

[Files]
Source: "..\target\release\{#AppExe}"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\LICENSE"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{userprograms}\TriDragForIwmei"; Filename: "{app}\{#AppExe}"; WorkingDir: "{app}"

[Run]
Filename: "{app}\{#AppExe}"; Description: "{cm:LaunchProgram,TriDragForIwmei}"; Flags: nowait postinstall skipifsilent unchecked

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueName: "TriDragForIwmei"; Flags: uninsdeletevalue; ValueType: none
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run"; ValueName: "TriDragForIwmei"; Flags: uninsdeletevalue; ValueType: none

[Code]
function LocalFree(Memory: LongWord): LongWord;
  external 'LocalFree@kernel32.dll stdcall';
function ConvertStringSidToSid(SidText: String; var Sid: LongWord): Boolean;
  external 'ConvertStringSidToSidW@advapi32.dll stdcall';
function LookupAccountSid(SystemName, Sid: LongWord; AccountName: String;
  var AccountSize: Cardinal; DomainName: String; var DomainSize, Use: Cardinal): Boolean;
  external 'LookupAccountSidW@advapi32.dll stdcall';
function GetUserNameEx(NameFormat: Cardinal; NameBuffer: String; var BufferSize: Cardinal): Boolean;
  external 'GetUserNameExW@secur32.dll stdcall';

function SameUser(const TaskUser: String): Boolean;
var
  Account, Domain, Current, Qualified: String;
  Sid: LongWord;
  AccountSize, DomainSize, CurrentSize, Use: Cardinal;
begin
  Result := False;
  CurrentSize := 512;
  Current := StringOfChar(#0, CurrentSize);
  if not GetUserNameEx(2, Current, CurrentSize) then
    RaiseException('Cannot resolve current account name');
  Current := Copy(Current, 1, CurrentSize);
  Qualified := TaskUser;
  if Copy(TaskUser, 1, 4) = 'S-1-' then begin
    if not ConvertStringSidToSid(TaskUser, Sid) then
      RaiseException('Invalid legacy startup account SID');
    try
      AccountSize := 512;
      DomainSize := 512;
      Account := StringOfChar(#0, AccountSize);
      Domain := StringOfChar(#0, DomainSize);
      if not LookupAccountSid(0, Sid, Account, AccountSize, Domain, DomainSize, Use) then
        RaiseException('Cannot resolve legacy startup account SID');
      Qualified := Copy(Domain, 1, Pos(#0, Domain) - 1) + '\' +
        Copy(Account, 1, Pos(#0, Account) - 1);
    finally
      LocalFree(Sid);
    end;
  end;
  Result := CompareText(Qualified, Current) = 0;
end;
function RemoveOwnedLegacyTask: Boolean;
var
  Service, Root, Folders, Folder, Tasks, Task, Def, Action: Variant;
  I, J: Integer;
begin
  Result := False;
  try
    Service := CreateOleObject('Schedule.Service');
    Service.Connect();
    Root := Service.GetFolder('\');
    Folders := Root.GetFolders(0);
    for I := 1 to Folders.Count do begin
      Folder := Folders.Item(I);
      if CompareText(Folder.Name, 'TriDragForIwmei') = 0 then begin
        Tasks := Folder.GetTasks(1);
        for J := 1 to Tasks.Count do begin
          Task := Tasks.Item(J);
          if CompareText(Task.Name, 'TriDragForIwmeiStartup') = 0 then begin
            Def := Task.Definition;
            if CompareText(Def.RegistrationInfo.Description, 'Start Three-Finger Drag at logon') <> 0 then
              Continue;
            if Def.Actions.Count <> 1 then
              Continue;
            Action := Def.Actions.Item(1);
            if CompareText(ExtractFileName(Action.Path), '{#AppExe}') <> 0 then
              Continue;
            if not SameUser(Def.Principal.UserId) then
              Continue;
            Folder.DeleteTask(Task.Name, 0);
            Log('Removed the current user''s legacy TriDrag logon task.');
            Break;
          end;
        end;
        Break;
      end;
    end;
    Result := True;
  except
    Log('Legacy TriDrag task cleanup: ' + GetExceptionMessage);
  end;
end;

procedure BrowseInstallDirectory(Sender: TObject);
var
  Selected, Parent: String;
begin
  Selected := WizardForm.DirEdit.Text;
  while (Selected <> '') and not DirExists(Selected) do begin
    Parent := ExtractFileDir(Selected);
    if Parent = Selected then begin
      Selected := '';
      Break;
    end;
    Selected := Parent;
  end;
  if BrowseForFolder(SetupMessage(msgBrowseDialogTitle), Selected, True) then
    WizardForm.DirEdit.Text := Selected;
end;

procedure InitializeWizard;
begin
  WizardForm.DirBrowseButton.OnClick := @BrowseInstallDirectory;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  Result := '';
  if Length(AddBackslash(WizardDirValue) + '{#AppExe}') > 257 then
    Result := ExpandConstant('{cm:PathTooLong}');
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  Code: Integer;
begin
  if CurStep = ssPostInstall then begin
    if not Exec(ExpandConstant('{app}\{#AppExe}'), '--sync-startup', '', SW_HIDE, ewWaitUntilTerminated, Code) or (Code <> 0) then
      SuppressibleMsgBox(ExpandConstant('{cm:StartupSyncFailed}'), mbError, MB_OK, IDOK)
    else if not RemoveOwnedLegacyTask then
      SuppressibleMsgBox(ExpandConstant('{cm:LegacyCleanupFailed}'), mbError, MB_OK, IDOK);
  end;
end;

function GetFileAttributes(Path: String): LongWord;
  external 'GetFileAttributesW@kernel32.dll stdcall';

procedure RemoveOwnedFile(const Path: String);
var
  Attr: LongWord;
begin
  Attr := GetFileAttributes(Path);
  if Attr = $FFFFFFFF then
    Exit;
  if (Attr and $410) <> 0 then begin
    Log('Skipped a non-regular TriDrag path: ' + Path);
    Exit;
  end;
  if not DeleteFile(Path) then
    Log('Could not remove TriDrag file: ' + Path);
end;

procedure RemoveDataDirectory(const Path: String; IncludeConfig: Boolean);
var
  Attr: LongWord;
begin
  Attr := GetFileAttributes(Path);
  if (Attr = $FFFFFFFF) or ((Attr and $10) = 0) or ((Attr and $400) <> 0) then
    Exit;
  if IncludeConfig then
    RemoveOwnedFile(AddBackslash(Path) + 'config.json');
  RemoveOwnedFile(AddBackslash(Path) + 'tridragforiwmei.log');
  RemoveDir(Path);  { never recurse or delete any other files }
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usUninstall then begin
    if not RemoveOwnedLegacyTask then
      SuppressibleMsgBox(ExpandConstant('{cm:LegacyCleanupFailed}'), mbError, MB_OK, IDOK);
  end;
  if CurUninstallStep = usPostUninstall then begin
    RemoveDataDirectory(ExpandConstant('{userappdata}\TriDragForIwmei'), True);
    RemoveDataDirectory(ExpandConstant('{%TEMP}\TriDragForIwmei'), False);
    RemoveOwnedFile(ExpandConstant('{%TEMP}\tridragforiwmei_task.xml'));
  end;
end;
