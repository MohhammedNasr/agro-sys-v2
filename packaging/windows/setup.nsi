Unicode true
!include "LogicLib.nsh"
!include "x64.nsh"

Name "AgroNova"
OutFile "AgroNovaSetup.exe"
RequestExecutionLevel user
InstallDir "$LOCALAPPDATA\Programs\AgroNova Workspace"
Icon "AgroNova.ico"
UninstallIcon "AgroNova.ico"
AutoCloseWindow true
ShowInstDetails nevershow
Page instfiles
UninstPage uninstConfirm
UninstPage instfiles

!ifndef BUILD_NUMBER
  !define BUILD_NUMBER 0
!endif
VIProductVersion "1.0.${BUILD_NUMBER}.0"
VIAddVersionKey "ProductName" "AgroNova"
VIAddVersionKey "CompanyName" "AgroNova"
VIAddVersionKey "FileDescription" "AgroNova Workspace Setup"
VIAddVersionKey "FileVersion" "1.0.${BUILD_NUMBER}.0"
VIAddVersionKey "LegalCopyright" "AgroNova"
!define Site "https://agro-sys-v2.vercel.app/"
!define UninstallKey "Software\Microsoft\Windows\CurrentVersion\Uninstall\AgroNova.Workspace"
Var BrowserPath

!macro FindBrowser location
  ${If} $BrowserPath == ""
    ${If} ${FileExists} "${location}"
      StrCpy $BrowserPath "${location}"
    ${EndIf}
  ${EndIf}
!macroend

Function .onInit
  SetShellVarContext current
  !insertmacro FindBrowser "$PROGRAMFILES32\Microsoft\Edge\Application\msedge.exe"
  ${If} ${RunningX64}
    !insertmacro FindBrowser "$PROGRAMFILES64\Microsoft\Edge\Application\msedge.exe"
  ${EndIf}
  !insertmacro FindBrowser "$LOCALAPPDATA\Microsoft\Edge\Application\msedge.exe"
  ${If} ${RunningX64}
    !insertmacro FindBrowser "$PROGRAMFILES64\Google\Chrome\Application\chrome.exe"
  ${EndIf}
  !insertmacro FindBrowser "$PROGRAMFILES32\Google\Chrome\Application\chrome.exe"
  !insertmacro FindBrowser "$LOCALAPPDATA\Google\Chrome\Application\chrome.exe"
  ${If} $BrowserPath == ""
    MessageBox MB_OK|MB_ICONINFORMATION "AgroNova requires Microsoft Edge or Google Chrome. You can also use ${Site} in your browser." /SD IDOK
    SetErrorLevel 2
    Abort
  ${EndIf}
FunctionEnd

Section
  SetOutPath "$INSTDIR"
  File "AgroNova.ico"
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  ClearErrors
  CreateShortcut "$SMPROGRAMS\AgroNova.lnk" "$BrowserPath" "--app=${Site}" "$INSTDIR\AgroNova.ico"
  IfErrors installFailed
  CreateShortcut "$DESKTOP\AgroNova.lnk" "$BrowserPath" "--app=${Site}" "$INSTDIR\AgroNova.ico"
  IfErrors installFailed
  WriteRegStr HKCU "${UninstallKey}" "DisplayName" "AgroNova"
  WriteRegStr HKCU "${UninstallKey}" "DisplayIcon" "$INSTDIR\AgroNova.ico"
  WriteRegStr HKCU "${UninstallKey}" "Publisher" "AgroNova"
  WriteRegStr HKCU "${UninstallKey}" "DisplayVersion" "1.0.${BUILD_NUMBER}"
  WriteRegStr HKCU "${UninstallKey}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegDWORD HKCU "${UninstallKey}" "NoModify" 1
  WriteRegDWORD HKCU "${UninstallKey}" "NoRepair" 1
  IfSilent done
  ExecShell "open" "$SMPROGRAMS\AgroNova.lnk"
  Goto done
  installFailed:
    SetErrorLevel 1
    Abort "Windows could not create the AgroNova shortcut."
  done:
SectionEnd

Section "Uninstall"
  SetShellVarContext current
  Delete "$SMPROGRAMS\AgroNova.lnk"
  Delete "$DESKTOP\AgroNova.lnk"
  DeleteRegKey HKCU "${UninstallKey}"
  Delete "$INSTDIR\AgroNova.ico"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
SectionEnd
