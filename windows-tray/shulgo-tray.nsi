; The installer for ShulGo on Windows 7 and 8: the PowerShell tray icon (shulgo-tray.ps1), put in the Start menu, started
; at login, and taken away again from Add or Remove Programs like anything else.
;
;   makensis -DVERSION=1.2.0 -DOUT=ShulGo-Setup-Windows-7-8.exe shulgo-tray.nsi
;
; makensis runs on Linux and the Mac too, so packaging/build-linux-widgets.sh builds this along with the Linux packages.
; Everything goes into the person's own profile: no administrator, and nothing for another user of the computer to find.

Unicode true
!include MUI2.nsh
!include LogicLib.nsh

!ifndef VERSION
  !define VERSION 0.0.0
!endif
!ifndef OUT
  !define OUT ShulGo-Setup-Windows-7-8.exe
!endif

!define UNINSTALL "Software\Microsoft\Windows\CurrentVersion\Uninstall\ShulGoTray"
!define RUN       "Software\Microsoft\Windows\CurrentVersion\Run"
!define POWERSHELL "$WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe"
; -STA because PowerShell 2 is not single-threaded by default and Windows Forms wants it to be.
!define OPTIONS   "-STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File"

Name "ShulGo"
OutFile "${OUT}"
InstallDir "$LOCALAPPDATA\Programs\ShulGo for Windows 7 and 8"
InstallDirRegKey HKCU "${UNINSTALL}" "InstallLocation"
RequestExecutionLevel user
SetCompressor /SOLID lzma
BrandingText "shulgo.com"
VIProductVersion "${VERSION}.0"
VIAddVersionKey ProductName "ShulGo"
VIAddVersionKey CompanyName "ShulGo"
VIAddVersionKey FileDescription "ShulGo for Windows 7 and 8"
VIAddVersionKey FileVersion "${VERSION}"
VIAddVersionKey LegalCopyright "ShulGo"

!define MUI_ICON "shulgo.ico"
!define MUI_UNICON "shulgo.ico"
!define MUI_WELCOMEPAGE_TEXT "The next minyan near you, beside the clock. And when it is for later: today's, tomorrow's, or any day's in the next month.$\r$\n$\r$\nThis is ShulGo for Windows 7, 8 and 8.1. On Windows 10 and 11, the other ShulGo installer is the one to use.$\r$\n$\r$\n$_CLICK"
!define MUI_FINISHPAGE_RUN
!define MUI_FINISHPAGE_RUN_TEXT "Start ShulGo"
!define MUI_FINISHPAGE_RUN_FUNCTION StartIt
!define MUI_FINISHPAGE_TEXT "ShulGo is installed, and starts by itself when you log in.$\r$\n$\r$\nLook for its icon beside the clock. Right-click it to find a minyan."
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE English

Function StartIt
  ExecShell "" "$SMPROGRAMS\ShulGo.lnk"
FunctionEnd

Section "ShulGo"
  ; An older copy that is running has to let go first, and is asked rather than killed.
  ${If} ${FileExists} "$INSTDIR\shulgo-tray.ps1"
    nsExec::Exec '"${POWERSHELL}" ${OPTIONS} "$INSTDIR\shulgo-tray.ps1" -Quit'
    Pop $0
  ${EndIf}

  SetOutPath "$INSTDIR"
  File shulgo-tray.ps1
  File shulgo.ico
  WriteUninstaller "$INSTDIR\Uninstall ShulGo.exe"

  CreateShortCut "$SMPROGRAMS\ShulGo.lnk" "${POWERSHELL}" '${OPTIONS} "$INSTDIR\shulgo-tray.ps1"' "$INSTDIR\shulgo.ico" 0 SW_SHOWMINIMIZED "" "The next minyan near you"
  WriteRegStr HKCU "${RUN}" "ShulGoTray" '"${POWERSHELL}" ${OPTIONS} "$INSTDIR\shulgo-tray.ps1"'

  WriteRegStr   HKCU "${UNINSTALL}" "DisplayName" "ShulGo"
  WriteRegStr   HKCU "${UNINSTALL}" "DisplayVersion" "${VERSION}"
  WriteRegStr   HKCU "${UNINSTALL}" "Publisher" "ShulGo"
  WriteRegStr   HKCU "${UNINSTALL}" "DisplayIcon" "$INSTDIR\shulgo.ico"
  WriteRegStr   HKCU "${UNINSTALL}" "URLInfoAbout" "https://shulgo.com/download"
  WriteRegStr   HKCU "${UNINSTALL}" "InstallLocation" "$INSTDIR"
  WriteRegStr   HKCU "${UNINSTALL}" "UninstallString" '"$INSTDIR\Uninstall ShulGo.exe"'
  WriteRegStr   HKCU "${UNINSTALL}" "QuietUninstallString" '"$INSTDIR\Uninstall ShulGo.exe" /S'
  WriteRegDWORD HKCU "${UNINSTALL}" "NoModify" 1
  WriteRegDWORD HKCU "${UNINSTALL}" "NoRepair" 1
  WriteRegDWORD HKCU "${UNINSTALL}" "EstimatedSize" 200

  ; Windows 7 as it came can't speak the encryption every website now asks for. Say so here, while somebody is looking,
  ; rather than leave them an icon that never has any times.
  ${IfNot} ${Silent}
    nsExec::Exec '"${POWERSHELL}" ${OPTIONS} "$INSTDIR\shulgo-tray.ps1" -Check'
    Pop $0
    ${If} $0 != 0
      MessageBox MB_YESNO|MB_ICONINFORMATION "ShulGo is installed, but it couldn't reach shulgo.com from this computer.$\r$\n$\r$\nIf you are on the internet, Windows needs two free updates from Microsoft first: .NET Framework 4.8, then Windows Management Framework 5.1.$\r$\n$\r$\nOpen Microsoft's download page now?" IDNO noThanks
      ExecShell "open" "https://www.microsoft.com/download/details.aspx?id=54616"
      noThanks:
    ${EndIf}
  ${EndIf}
SectionEnd

Section "Uninstall"
  ; The same question the desktop app's uninstaller asks, with the same default: keep them, because reinstalling is the
  ; ordinary reason to uninstall. -Forget deletes the settings; either way the copy that is running stops.
  StrCpy $1 "-Quit"
  MessageBox MB_YESNO|MB_ICONQUESTION|MB_DEFBUTTON2 "Also forget your place, and the key that links this computer to your ShulGo account?$\r$\n$\r$\nChoose No if you are reinstalling.$\r$\n$\r$\nEither way, you can unlink this computer at shulgo.com/account/devices." /SD IDNO IDNO keepThem
    StrCpy $1 "-Forget"
  keepThem:
  nsExec::Exec '"${POWERSHELL}" ${OPTIONS} "$INSTDIR\shulgo-tray.ps1" $1'
  Pop $0

  Delete "$SMPROGRAMS\ShulGo.lnk"
  DeleteRegValue HKCU "${RUN}" "ShulGoTray"
  DeleteRegKey HKCU "${UNINSTALL}"
  Delete "$INSTDIR\shulgo-tray.ps1"
  Delete "$INSTDIR\shulgo.ico"
  Delete "$INSTDIR\Uninstall ShulGo.exe"
  RMDir "$INSTDIR"
SectionEnd
