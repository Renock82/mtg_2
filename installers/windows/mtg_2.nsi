; mtg_2 setup for Windows 10/11 — built with NSIS (makensis) by tools/build_installers.sh.
; Per-user install (no administrator rights), default C:\MTG\mtg_2 so the program finds C:\MTG
; (card pictures, set symbols, pack photos, exports) one folder up. The uninstaller removes only
; the program's own files: your C:\MTG cards, cache, decks and saved collections are never touched.
Unicode true
!include "MUI2.nsh"

!ifndef VERSION
  !define VERSION "2026.11.30"
!endif
!ifndef BUILD
  !define BUILD "..\..\build"
!endif

Name "mtg_2"
OutFile "${BUILD}\mtg_2-setup.exe"
InstallDir "C:\MTG\mtg_2"
RequestExecutionLevel user
SetCompressor /SOLID lzma
BrandingText "mtg_2 ${VERSION}"
VIProductVersion "2.0.0.0"
VIAddVersionKey "ProductName" "mtg_2"
VIAddVersionKey "FileDescription" "mtg_2 setup"
VIAddVersionKey "FileVersion" "${VERSION}"
VIAddVersionKey "ProductVersion" "${VERSION}"
VIAddVersionKey "LegalCopyright" "Personal use"

!define MUI_ICON "..\..\icon.ico"
!define MUI_UNICON "..\..\icon.ico"
!define MUI_ABORTWARNING
!define MUI_WELCOMEPAGE_TITLE "mtg_2 setup"
!define MUI_WELCOMEPAGE_TEXT "This installs mtg_2, your Magic: The Gathering workbench.$\r$\n$\r$\nIt goes in C:\MTG\mtg_2 unless you choose otherwise, and it uses the folder above it (C:\MTG) for card pictures, set symbols, pack photos and exports, the same as before.$\r$\n$\r$\nYour saved collections and decks stay where they are."
!define MUI_FINISHPAGE_RUN "$INSTDIR\mtg_2.exe"
!define MUI_FINISHPAGE_RUN_TEXT "Start mtg_2 now"

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_COMPONENTS
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"

!define UNINST_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\mtg_2"

Section "mtg_2 (required)" SecMain
  SectionIn RO
  SetOutPath "$INSTDIR"
  File "${BUILD}\mtg_2.exe"
  File "${BUILD}\mtg_2.pck"
  File "..\..\icon.ico"
  WriteUninstaller "$INSTDIR\Uninstall mtg_2.exe"
  CreateDirectory "$SMPROGRAMS\mtg_2"
  CreateShortcut "$SMPROGRAMS\mtg_2\mtg_2.lnk" "$INSTDIR\mtg_2.exe" "" "$INSTDIR\icon.ico"
  CreateShortcut "$SMPROGRAMS\mtg_2\Uninstall mtg_2.lnk" "$INSTDIR\Uninstall mtg_2.exe"
  ; Settings > Apps entry (for this user)
  WriteRegStr HKCU "${UNINST_KEY}" "DisplayName" "mtg_2"
  WriteRegStr HKCU "${UNINST_KEY}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "${UNINST_KEY}" "Publisher" "Renock82"
  WriteRegStr HKCU "${UNINST_KEY}" "DisplayIcon" "$INSTDIR\icon.ico"
  WriteRegStr HKCU "${UNINST_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UNINST_KEY}" "UninstallString" '"$INSTDIR\Uninstall mtg_2.exe"'
  WriteRegDWORD HKCU "${UNINST_KEY}" "NoModify" 1
  WriteRegDWORD HKCU "${UNINST_KEY}" "NoRepair" 1
  WriteRegDWORD HKCU "${UNINST_KEY}" "EstimatedSize" 160000
SectionEnd

Section "Desktop shortcut" SecDesktop
  CreateShortcut "$DESKTOP\mtg_2.lnk" "$INSTDIR\mtg_2.exe" "" "$INSTDIR\icon.ico"
SectionEnd

!insertmacro MUI_FUNCTION_DESCRIPTION_BEGIN
  !insertmacro MUI_DESCRIPTION_TEXT ${SecMain} "The program (mtg_2.exe and its data)."
  !insertmacro MUI_DESCRIPTION_TEXT ${SecDesktop} "An mtg_2 icon on your desktop."
!insertmacro MUI_FUNCTION_DESCRIPTION_END

Section "Uninstall"
  Delete "$INSTDIR\mtg_2.exe"
  Delete "$INSTDIR\mtg_2.pck"
  Delete "$INSTDIR\icon.ico"
  Delete "$INSTDIR\Uninstall mtg_2.exe"
  Delete "$SMPROGRAMS\mtg_2\mtg_2.lnk"
  Delete "$SMPROGRAMS\mtg_2\Uninstall mtg_2.lnk"
  RMDir "$SMPROGRAMS\mtg_2"
  Delete "$DESKTOP\mtg_2.lnk"
  ; only removed if empty: anything else you keep in the folder stays
  RMDir "$INSTDIR"
  DeleteRegKey HKCU "${UNINST_KEY}"
SectionEnd
