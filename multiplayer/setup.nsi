; Setup for "Noita Multiplayer": puts the launcher in the user's own programs folder and the
; multiplayer mod into the Noita folder. Built by build.sh, which passes the values in ${...}.
;
; The launcher updates itself with /UPDATE /D=<its folder>: no first and last window, and it opens again.
; Options for tests: /S (no windows), /NOITA=<folder with noita.exe>, /D=<launcher folder> (last one)

Unicode true
ManifestDPIAware true
ManifestSupportedOS all
RequestExecutionLevel user
SetCompressor /SOLID lzma
SetCompressorDictSize 64

!define NAME "Noita Multiplayer"
!define UNINSTALL_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\NoitaMultiplayer"
; tells which version of the mod is installed, and that it came from this setup
!define MARKER "setup_build.txt"
; official address of Microsoft's "Visual C++ v14 Redistributable (x86)"
!define VC_URL "https://aka.ms/vc14/vc_redist.x86.exe"

Name "${NAME}"
OutFile "${OUT}"
InstallDir "$LOCALAPPDATA\Programs\${NAME}"
InstallDirRegKey HKCU "${UNINSTALL_KEY}" "InstallLocation"
BrandingText "${NAME} ${VERSION} (${BUILD})"
AllowSkipFiles off
ShowInstDetails nevershow
ShowUninstDetails nevershow

VIProductVersion "${NUMBERS}.0"
VIAddVersionKey /LANG=0 "ProductName" "${NAME}"
VIAddVersionKey /LANG=0 "ProductVersion" "${VERSION} (${BUILD})"
VIAddVersionKey /LANG=0 "FileVersion" "${VERSION} (${BUILD})"
VIAddVersionKey /LANG=0 "FileDescription" "${NAME} setup"
VIAddVersionKey /LANG=0 "LegalCopyright" "Unofficial build of Noita Entangled Worlds (MIT OR Apache-2.0)"

!include MUI2.nsh
!include LogicLib.nsh
!include WinVer.nsh
!include x64.nsh
!include FileFunc.nsh
!include WordFunc.nsh

Var NoitaDir     ; folder with noita.exe
Var ModDir       ; $NoitaDir\mods\quant.ew
Var KnownFolder  ; 1: the launcher already uses this Noita folder
Var ModOnly      ; 1: started with administrator rights, only to copy the mod
Var Updating     ; 1: started by the launcher, which closes itself now
Var OldModKept   ; 1: the previous mod still waits in quant.ew-old
Var FinishText
Var FolderField
Var FolderButton

; ---------------------------------------------------------------- windows

!define MUI_ICON "${ICON}"
!define MUI_UNICON "${ICON}"
!define MUI_WELCOMEFINISHPAGE_BITMAP "welcome.bmp"

!define MUI_WELCOMEPAGE_TITLE "${NAME}"
!define MUI_WELCOMEPAGE_TEXT "$(T_INTRO)"
!define MUI_PAGE_CUSTOMFUNCTION_PRE StartPagePre
!define MUI_PAGE_CUSTOMFUNCTION_SHOW StartPageShow
!define MUI_PAGE_CUSTOMFUNCTION_LEAVE StartPageLeave
!insertmacro MUI_PAGE_WELCOME

!insertmacro MUI_PAGE_INSTFILES

!define MUI_FINISHPAGE_TITLE "$(T_READY)"
!define MUI_FINISHPAGE_TEXT "$FinishText"
!define MUI_FINISHPAGE_NOREBOOTSUPPORT
!define MUI_FINISHPAGE_RUN
!define MUI_FINISHPAGE_RUN_TEXT "$(T_RUN)"
!define MUI_FINISHPAGE_RUN_FUNCTION StartLauncher
!define MUI_PAGE_CUSTOMFUNCTION_PRE FinishPagePre
!define MUI_PAGE_CUSTOMFUNCTION_SHOW FinishPageShow
!insertmacro MUI_PAGE_FINISH

!define MUI_PAGE_HEADER_SUBTEXT "$(T_REMOVE)"
!define MUI_UNCONFIRMPAGE_TEXT_TOP "$(T_STAY)"
!define MUI_UNCONFIRMPAGE_TEXT_LOCATION "$(T_FOLDER)"
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

; Windows' language decides; English for everything but French
!insertmacro MUI_LANGUAGE "English"
!insertmacro MUI_LANGUAGE "French"

LangString T_INTRO ${LANG_ENGLISH} "This installs everything you need to play Noita with your friends: the launcher and the multiplayer mod.$\r$\n$\r$\nYour saves and settings stay as they are. If you already have the mod, it is replaced by this version.$\r$\n$\r$\nPlease close Noita first."
LangString T_INTRO ${LANG_FRENCH} "Ce programme installe tout ce qu'il faut pour jouer à Noita avec tes amis : le lanceur et le mod multijoueur.$\r$\n$\r$\nTes sauvegardes et tes réglages ne changent pas. Si tu as déjà le mod, il est remplacé par cette version.$\r$\n$\r$\nFerme d'abord Noita."
LangString T_FOUND ${LANG_ENGLISH} "Noita is here:"
LangString T_FOUND ${LANG_FRENCH} "Noita se trouve ici :"
LangString T_NOTFOUND ${LANG_ENGLISH} "Noita wasn't found. Please choose the file noita.exe:"
LangString T_NOTFOUND ${LANG_FRENCH} "Noita est introuvable. Choisis le fichier noita.exe :"
LangString T_WHERE ${LANG_ENGLISH} "In Steam: right-click Noita > Manage > Browse local files. That is the folder with noita.exe."
LangString T_WHERE ${LANG_FRENCH} "Dans Steam : clic droit sur Noita > Gérer > Parcourir les fichiers locaux. C'est le dossier qui contient noita.exe."
LangString T_CHOOSE ${LANG_ENGLISH} "Choose..."
LangString T_CHOOSE ${LANG_FRENCH} "Choisir..."
LangString T_NOEXE ${LANG_ENGLISH} "There is no noita.exe in this folder:$\r$\n$NoitaDir$\r$\n$\r$\nPlease choose the folder where Noita is installed."
LangString T_NOEXE ${LANG_FRENCH} "Il n'y a pas de noita.exe dans ce dossier :$\r$\n$NoitaDir$\r$\n$\r$\nChoisis le dossier où Noita est installé."
LangString T_COPY ${LANG_ENGLISH} "Copying the launcher and the mod..."
LangString T_COPY ${LANG_FRENCH} "Copie du lanceur et du mod..."
LangString T_READY ${LANG_ENGLISH} "Ready to play!"
LangString T_READY ${LANG_FRENCH} "Prêt à jouer !"
LangString T_START ${LANG_ENGLISH} "To play together, always open the new icon “${NAME}” on your desktop."
LangString T_START ${LANG_FRENCH} "Pour jouer ensemble, ouvre toujours la nouvelle icône « ${NAME} » sur ton bureau."
LangString T_FIRST ${LANG_ENGLISH} "First start Noita once on its own, open “Mods” in its menu and close it again. Then open the new icon “${NAME}” on your desktop."
LangString T_FIRST ${LANG_FRENCH} "Lance d'abord Noita une fois tout seul, ouvre « Mods » dans son menu, puis ferme-le. Ouvre ensuite la nouvelle icône « ${NAME} » sur ton bureau."
LangString T_SAME ${LANG_ENGLISH} "Everybody you play with needs this same version. When the launcher shows a red button “Update available”, finish your shared run first. Then everybody clicks it."
LangString T_SAME ${LANG_FRENCH} "Tous les joueurs doivent avoir cette même version. Quand le lanceur affiche un bouton rouge « Mise à jour disponible », finissez d'abord votre partie commune. Ensuite, tout le monde clique dessus."
LangString T_RUN ${LANG_ENGLISH} "Open the launcher now"
LangString T_RUN ${LANG_FRENCH} "Ouvrir le lanceur maintenant"
LangString T_WINDOWS ${LANG_ENGLISH} "This needs Windows 10 or 11 (64-bit)."
LangString T_WINDOWS ${LANG_FRENCH} "Il faut Windows 10 ou 11 (64 bits)."
LangString T_TWICE ${LANG_ENGLISH} "This setup is already open."
LangString T_TWICE ${LANG_FRENCH} "Cette installation est déjà ouverte."
LangString T_NOITA_OPEN ${LANG_ENGLISH} "Noita is still open. Please close it, then click “Retry”."
LangString T_NOITA_OPEN ${LANG_FRENCH} "Noita est encore ouvert. Ferme-le, puis clique sur « Réessayer »."
LangString T_LAUNCHER_OPEN ${LANG_ENGLISH} "The launcher (the window “Noita Proxy”) is still open. Please close it, then click “Retry”."
LangString T_LAUNCHER_OPEN ${LANG_FRENCH} "Le lanceur (la fenêtre « Noita Proxy ») est encore ouvert. Ferme-le, puis clique sur « Réessayer »."
LangString T_IN_USE ${LANG_ENGLISH} "The old version of the mod is still in use. Please close Noita and all windows that show the Noita folder, then click “Retry”."
LangString T_IN_USE ${LANG_FRENCH} "L'ancienne version du mod est encore utilisée. Ferme Noita et toutes les fenêtres qui montrent le dossier de Noita, puis clique sur « Réessayer »."
LangString T_ADMIN ${LANG_ENGLISH} "Windows protects your Noita folder. In the next window, please click “Yes”, so that the mod can be copied there."
LangString T_ADMIN ${LANG_FRENCH} "Windows protège ton dossier Noita. Dans la prochaine fenêtre, clique sur « Oui » pour que le mod puisse y être copié."
LangString T_NOT_COPIED ${LANG_ENGLISH} "The mod couldn't be copied into the Noita folder:$\r$\n$ModDir$\r$\n$\r$\nNothing was changed. Please close Noita and try again."
LangString T_NOT_COPIED ${LANG_FRENCH} "Le mod n'a pas pu être copié dans le dossier de Noita :$\r$\n$ModDir$\r$\n$\r$\nRien n'a été modifié. Ferme Noita et réessaie."
LangString T_MISSING ${LANG_ENGLISH} "These files disappeared right after they were copied:$\r$\n$0$\r$\nUsually it's the antivirus. In Windows Security, open “Virus & threat protection” > “Protection history”, allow them, then install again."
LangString T_MISSING ${LANG_FRENCH} "Ces fichiers ont disparu juste après la copie :$\r$\n$0$\r$\nEn général, c'est l'antivirus. Dans Sécurité Windows, ouvre « Protection contre les virus et menaces » > « Historique de protection », autorise-les, puis recommence l'installation."
LangString T_VC ${LANG_ENGLISH} "One more thing: this PC doesn't have “Visual C++ (x86)” from Microsoft. The multiplayer mod needs it.$\r$\n$\r$\nClick “OK” to download it from Microsoft in your browser. Then open the downloaded file and click “Install”."
LangString T_VC ${LANG_FRENCH} "Encore une chose : il manque « Visual C++ (x86) » de Microsoft sur ce PC. Le mod multijoueur en a besoin.$\r$\n$\r$\nClique sur « OK » pour le télécharger chez Microsoft dans ton navigateur. Ouvre ensuite le fichier téléchargé et clique sur « Installer »."
LangString T_REMOVE ${LANG_ENGLISH} "Remove the launcher and the multiplayer mod from this PC."
LangString T_REMOVE ${LANG_FRENCH} "Supprimer le lanceur et le mod multijoueur de ce PC."
LangString T_STAY ${LANG_ENGLISH} "Your saves and settings stay."
LangString T_STAY ${LANG_FRENCH} "Tes sauvegardes et tes réglages restent."
LangString T_FOLDER ${LANG_ENGLISH} "Folder:"
LangString T_FOLDER ${LANG_FRENCH} "Dossier :"
LangString T_LAUNCHER_LANG ${LANG_ENGLISH} "en-US"
LangString T_LAUNCHER_LANG ${LANG_FRENCH} "fr-FR"

; ---------------------------------------------------------------- helpers

; is a program running? file name on the stack -> 1 or 0
!macro IsRunningFunction UN
Function ${UN}IsRunning
  Exch $0
  Push $1
  Push $2
  Push $3
  Push $4
  StrCpy $4 0
  System::Call 'kernel32::CreateToolhelp32Snapshot(i 2, i 0) p .r1'
  System::Alloc 556 ; PROCESSENTRY32W
  Pop $2
  System::Call '*$2(i 556)'
  System::Call 'kernel32::Process32FirstW(p r1, p r2) i .r3'
  ${While} $3 <> 0
    System::Call '*$2(&v36, &w260 .r3)'
    ${If} $3 == $0
      StrCpy $4 1
      ${ExitWhile}
    ${EndIf}
    System::Call 'kernel32::Process32NextW(p r1, p r2) i .r3'
  ${EndWhile}
  System::Free $2
  System::Call 'kernel32::CloseHandle(p r1)'
  StrCpy $0 $4
  Pop $4
  Pop $3
  Pop $2
  Pop $1
  Exch $0
FunctionEnd
!macroend
!insertmacro IsRunningFunction ""
!insertmacro IsRunningFunction "un."

; asks the player to close a program, as often as needed
!macro WaitUntilClosed UN EXE MESSAGE
  ${Do}
    Push "${EXE}"
    Call ${UN}IsRunning
    Pop $0
    ${If} $0 = 0
      ${ExitDo}
    ${EndIf}
    ${If} ${Cmd} `MessageBox MB_RETRYCANCEL|MB_ICONEXCLAMATION "${MESSAGE}" /SD IDCANCEL IDCANCEL`
      Abort
    ${EndIf}
  ${Loop}
!macroend

; reads a UTF-8 file: path on the stack -> address of its text, 0 if there is none (System::Free it)
Function ReadUtf8
  Exch $0
  Push $1
  Push $2
  Push $3
  Push $4
  StrCpy $4 0
  ClearErrors
  FileOpen $1 $0 r
  ${IfNot} ${Errors}
    System::Call 'kernel32::GetFileSize(p r1, p 0) i .r2'
    IntOp $3 $2 + 2
    System::Alloc $3
    Pop $3
    System::Call 'kernel32::ReadFile(p r1, p r3, i r2, *i, p 0)'
    FileClose $1
    IntOp $4 $2 * 2
    IntOp $4 $4 + 2
    System::Alloc $4
    Pop $4
    System::Call 'kernel32::MultiByteToWideChar(i 65001, i 0, p r3, i r2, p r4, i r2)'
    System::Free $3
  ${EndIf}
  StrCpy $0 $4
  Pop $4
  Pop $3
  Pop $2
  Pop $1
  Exch $0
FunctionEnd

; address of a text on the stack -> the first "quoted value" in it, with double backslashes made single
Function QuotedValue
  Exch $0
  Push $1
  Push $2
  Push $3
  Push $4
  System::Call 'kernel32::lstrcpynW(w .r1, p r0, i ${NSIS_MAX_STRLEN})'
  StrCpy $0 ""
  StrCpy $2 0 ; position
  StrCpy $4 0 ; 1: inside the quotes
  ${Do}
    StrCpy $3 $1 1 $2
    IntOp $2 $2 + 1
    ${If} $3 == ""
      ${ExitDo}
    ${ElseIf} $3 == '"'
      ${If} $4 = 1
        ${ExitDo}
      ${EndIf}
      StrCpy $4 1
    ${ElseIf} $4 = 1
      ${If} $3 == "\"
        StrCpy $3 $1 1 $2
        IntOp $2 $2 + 1
      ${EndIf}
      StrCpy $0 "$0$3"
    ${EndIf}
  ${Loop}
  Pop $4
  Pop $3
  Pop $2
  Pop $1
  Exch $0
FunctionEnd

; ---------------------------------------------------------------- where is Noita?

; takes this folder if nothing was found before and noita.exe is in it
!macro TryFolder FOLDER
  Push "${FOLDER}"
  Call TryFolder
!macroend
Function TryFolder
  Exch $0
  Push $1
  ${If} $NoitaDir == ""
  ${AndIf} $0 != ""
    StrCpy $1 $0 1 -1
    ${If} $1 == "\"
      StrCpy $0 $0 -1
    ${EndIf}
    ${If} ${FileExists} "$0\noita.exe"
      StrCpy $NoitaDir $0
    ${EndIf}
  ${EndIf}
  Pop $1
  Pop $0
FunctionEnd

; looks through all game folders of Steam: Steam's own folder on the stack
Function TrySteam
  Exch $0
  Push $R1
  Push $R2
  ${If} $0 != ""
    Push "$0\steamapps\libraryfolders.vdf"
    Call ReadUtf8
    Pop $R1
    ${If} $R1 P<> 0
      StrCpy $R2 $R1
      ${Do}
        System::Call `shlwapi::StrStrIW(p R2, w '"path"') p .R2`
        ${If} $R2 P= 0
          ${ExitDo}
        ${EndIf}
        IntPtrOp $R2 $R2 + 12 ; behind "path"
        Push $R2
        Call QuotedValue
        Pop $1
        !insertmacro TryFolder "$1\steamapps\common\Noita"
      ${Loop}
      System::Free $R1
    ${EndIf}
    !insertmacro TryFolder "$0\steamapps\common\Noita"
  ${EndIf}
  Pop $R2
  Pop $R1
  Pop $0
FunctionEnd

Function TryDrive ; $9 is the disk with a backslash, and GetDrives needs $0 to $9 itself
  StrCpy $R2 $9 2
  !insertmacro TryFolder "$R2\SteamLibrary\steamapps\common\Noita"
  !insertmacro TryFolder "$R2\Steam\steamapps\common\Noita"
  !insertmacro TryFolder "$R2\Program Files (x86)\Steam\steamapps\common\Noita"
  !insertmacro TryFolder "$R2\GOG Games\Noita"
  !insertmacro TryFolder "$R2\Program Files (x86)\GOG Galaxy\Games\Noita"
  !insertmacro TryFolder "$R2\Games\Noita"
  Push "" ; GetDrives takes an answer from here
FunctionEnd

; the settings file that the launcher reads: next to the launcher if there is one -> $0
Function SettingsFile
  StrCpy $0 "$INSTDIR\proxy.ron"
  ${IfNot} ${FileExists} $0
    StrCpy $0 "$APPDATA\quant\entangledworlds\config\proxy.ron"
  ${EndIf}
FunctionEnd

Function FindNoita
  ; a launcher that was used before looks for the mod in its own Noita folder, so that one comes first
  Call SettingsFile
  Push $0
  Call ReadUtf8
  Pop $R1
  ${If} $R1 P<> 0
    System::Call 'shlwapi::StrStrIW(p R1, w "noita_exe:Some(") p .R2'
    ${If} $R2 P<> 0
      Push $R2
      Call QuotedValue
      Pop $1
      ${GetParent} $1 $1
      !insertmacro TryFolder $1
      ${If} $NoitaDir != ""
        StrCpy $KnownFolder 1
      ${EndIf}
    ${EndIf}
    System::Free $R1
  ${EndIf}

  ; Steam
  SetRegView 64
  ReadRegStr $1 HKLM "SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Steam App 881100" "InstallLocation"
  !insertmacro TryFolder $1
  SetRegView 32
  ReadRegStr $1 HKLM "SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Steam App 881100" "InstallLocation"
  !insertmacro TryFolder $1
  ReadRegStr $1 HKLM "SOFTWARE\Valve\Steam" "InstallPath"
  Push $1
  Call TrySteam
  ReadRegStr $1 HKCU "Software\Valve\Steam" "SteamPath" ; written with slashes instead of backslashes
  ${WordReplace} $1 "/" "\" "+" $1
  Push $1
  Call TrySteam

  ; GOG
  StrCpy $R1 0
  ${Do}
    EnumRegKey $1 HKLM "SOFTWARE\GOG.com\Games" $R1
    ${If} $1 == ""
      ${ExitDo}
    ${EndIf}
    ReadRegStr $1 HKLM "SOFTWARE\GOG.com\Games\$1" "path"
    !insertmacro TryFolder $1
    IntOp $R1 $R1 + 1
  ${Loop}

  ; the usual places on all disks
  ${If} $NoitaDir == ""
    ${GetDrives} "HDD" TryDrive
  ${EndIf}
FunctionEnd

; ---------------------------------------------------------------- first window

Function .onInit
  ${IfNot} ${RunningX64}
  ${OrIfNot} ${AtLeastWin10}
    MessageBox MB_OK|MB_ICONSTOP "$(T_WINDOWS)" /SD IDOK
    SetErrorLevel 3
    Quit
  ${EndIf}

  ${GetParameters} $0
  ClearErrors
  ${GetOptions} $0 "/MODONLY" $1
  ${IfNot} ${Errors}
    StrCpy $ModOnly 1
  ${Else}
    System::Call 'kernel32::CreateMutexW(p 0, i 0, w "NoitaMultiplayerSetup") p .r1 ?e'
    Pop $1
    ${If} $1 = 183 ; ERROR_ALREADY_EXISTS
      MessageBox MB_OK|MB_ICONINFORMATION "$(T_TWICE)" /SD IDOK
      SetErrorLevel 3
      Quit
    ${EndIf}
  ${EndIf}
  ClearErrors
  ${GetOptions} $0 "/UPDATE" $1
  ${IfNot} ${Errors}
    StrCpy $Updating 1
    ; up to 10 seconds; the launcher also saves its settings now, and FindNoita reads them
    ${For} $1 1 100
      Push "noita_proxy.exe"
      Call IsRunning
      Pop $2
      ${If} $2 = 0
        ${ExitFor}
      ${EndIf}
      Sleep 100
    ${Next}
  ${EndIf}
  ClearErrors
  ${GetOptions} $0 "/NOITA=" $NoitaDir
  ${If} ${Errors}
    StrCpy $NoitaDir ""
    Call FindNoita
  ${EndIf}
FunctionEnd

; moves a control of a ready-made page. Same units as "120u" and so on
!macro Place PAGE CONTROL X Y WIDTH HEIGHT
  System::Call '*(i ${X}, i ${Y}, i ${WIDTH}, i ${HEIGHT}) p .r0'
  System::Call 'user32::MapDialogRect(p ${PAGE}, p r0)'
  System::Call '*$0(i .r1, i .r2, i .r3, i .r4)'
  System::Free $0
  System::Call 'user32::SetWindowPos(p ${CONTROL}, p 0, i r1, i r2, i r3, i r4, i 0x14)' ; SWP_NOZORDER | SWP_NOACTIVATE
!macroend

Function StartPagePre
  ${If} $Updating = 1
  ${AndIf} $NoitaDir != ""
    Abort ; nothing to ask
  ${EndIf}
FunctionEnd

Function StartPageShow
  ; our own controls below the text, which gets less height for that
  !insertmacro Place $mui.WelcomePage $mui.WelcomePage.Text 120 45 200 84

  ${If} $NoitaDir == ""
    StrCpy $0 "$(T_NOTFOUND)"
    StrCpy $1 "$(T_WHERE)"
  ${Else}
    StrCpy $0 "$(T_FOUND)"
    StrCpy $1 ""
  ${EndIf}
  ${NSD_CreateLabel} 120u 132u 200u 10u $0
  Pop $0
  SetCtlColors $0 "${MUI_TEXTCOLOR}" "${MUI_BGCOLOR}"
  ${NSD_CreateText} 120u 142u 200u 13u $NoitaDir
  Pop $FolderField
  ${NSD_CreateButton} 270u 158u 50u 15u "$(T_CHOOSE)"
  Pop $FolderButton
  ${NSD_OnClick} $FolderButton ChooseNoita
  ${NSD_CreateLabel} 120u 159u 146u 33u $1
  Pop $0
  SetCtlColors $0 "${MUI_TEXTCOLOR}" "${MUI_BGCOLOR}"
  ${If} $KnownFolder = 1
    ; the launcher would keep using this folder, so another one makes no sense here
    SendMessage $FolderField ${EM_SETREADONLY} 1 0
    ShowWindow $FolderButton ${SW_HIDE}
  ${EndIf}
FunctionEnd

Function ChooseNoita
  Pop $0
  nsDialogs::SelectFileDialog open "" "noita.exe|noita.exe"
  Pop $0
  ${If} $0 != ""
    ${GetParent} $0 $0
    ${NSD_SetText} $FolderField $0
  ${EndIf}
FunctionEnd

Function StartPageLeave
  ${NSD_GetText} $FolderField $NoitaDir
  ; the folder itself, or one that players often pick instead
  ${WordReplace} $NoitaDir '"' "" "+" $1
  ${GetParent} $1 $2
  StrCpy $NoitaDir ""
  !insertmacro TryFolder "$1"
  !insertmacro TryFolder "$1\Noita"
  !insertmacro TryFolder "$1\steamapps\common\Noita"
  !insertmacro TryFolder "$2" ; ...\Noita\mods or ...\Noita\noita.exe
  ${If} $NoitaDir == ""
    StrCpy $NoitaDir $1
    ${If} $1 == ""
      MessageBox MB_OK|MB_ICONINFORMATION "$(T_NOTFOUND)$\r$\n$\r$\n$(T_WHERE)"
    ${Else}
      MessageBox MB_OK|MB_ICONEXCLAMATION "$(T_NOEXE)"
    ${EndIf}
    Abort
  ${EndIf}
FunctionEnd

; ---------------------------------------------------------------- copying

; replaces the mod; the old one comes back if something goes wrong
Function ReplaceMod
  RMDir /r "$ModDir-old" ; left over from an interrupted setup

  ${Do}
    System::Call 'kernel32::GetFileAttributesW(w "$ModDir") i .r0'
    ${If} $0 = -1 ; nothing there
      ${ExitDo}
    ${EndIf}
    IntOp $0 $0 & 0x400 ; FILE_ATTRIBUTE_REPARSE_POINT
    ClearErrors
    ${If} $0 <> 0
      RMDir "$ModDir" ; a link to another folder: remove only the link
    ${Else}
      Rename "$ModDir" "$ModDir-old"
      ${IfNot} ${Errors}
        StrCpy $OldModKept 1
        ${ExitDo}
      ${EndIf}
      SetErrors
    ${EndIf}
    ${If} ${Errors}
    ${AndIf} ${Cmd} `MessageBox MB_RETRYCANCEL|MB_ICONEXCLAMATION "$(T_IN_USE)" /SD IDCANCEL IDCANCEL`
      Abort
    ${EndIf}
  ${Loop}

  SetOutPath "$ModDir"
  File /r "${MOD}/*"
  ClearErrors
  FileOpen $0 "$ModDir\${MARKER}" w
  FileWrite $0 "${VERSION} (${BUILD})"
  FileClose $0
  ${If} ${Errors}
    Abort
  ${EndIf}
  SetOutPath "$NoitaDir"

  StrCpy $OldModKept 0
  RMDir /r "$ModDir-old"
FunctionEnd

Function .onInstFailed
  ${If} $OldModKept = 1
    SetOutPath "$NoitaDir"
    RMDir /r "$ModDir"
    Rename "$ModDir-old" "$ModDir"
  ${EndIf}
FunctionEnd

; the installed version of the mod, empty if there is none -> $0
Function InstalledBuild
  StrCpy $0 ""
  ClearErrors
  FileOpen $1 "$ModDir\${MARKER}" r
  ${IfNot} ${Errors}
    FileRead $1 $0
    FileClose $1
  ${EndIf}
FunctionEnd

; language and Noita folder for the launcher, so that it doesn't ask. Never touches existing settings
Function WriteSettings
  Call SettingsFile
  ${If} ${FileExists} $0
    Return
  ${EndIf}
  StrCpy $R0 $0
  ${WordReplace} "$NoitaDir\noita.exe" "\" "\\" "+" $1
  StrCpy $2 ""
  ; other languages than these two: the launcher asks
  System::Call 'kernel32::GetUserDefaultUILanguage() i .r3'
  IntOp $3 $3 & 0x3ff
  ${If} $3 = 9
  ${OrIf} $3 = 12
    StrCpy $2 'app:(lang_id:Some("$(T_LAUNCHER_LANG)")),'
  ${EndIf}
  StrCpy $1 '($2paths:(noita_exe:Some("$1")))'
  ; NSIS itself can't write UTF-8
  System::Call 'kernel32::WideCharToMultiByte(i 65001, i 0, w r1, i -1, p 0, i 0, p 0, p 0) i .r2'
  System::Alloc $2
  Pop $3
  System::Call 'kernel32::WideCharToMultiByte(i 65001, i 0, w r1, i -1, p r3, i r2, p 0, p 0)'
  IntOp $2 $2 - 1 ; without the closing zero
  ${GetParent} $R0 $4
  CreateDirectory $4
  ClearErrors
  FileOpen $4 $R0 w
  ${IfNot} ${Errors}
    System::Call 'kernel32::WriteFile(p r4, p r3, i r2, *i, p 0)'
    FileClose $4
  ${EndIf}
  System::Free $3
FunctionEnd

!macro Missing FILE
  ${IfNot} ${FileExists} "${FILE}"
    StrCpy $0 "$0${FILE}$\r$\n"
  ${EndIf}
!macroend

Section
  ; no file names in the window: some of them would tell players about things they haven't found yet
  DetailPrint "$(T_COPY)"
  SetDetailsPrint none
  StrCpy $ModDir "$NoitaDir\mods\quant.ew"
  ${If} $NoitaDir == ""
  ${OrIfNot} ${FileExists} "$NoitaDir\noita.exe"
    SetErrorLevel 4 ; only without windows: the first window checks this
    Abort
  ${EndIf}

  ${If} $ModOnly = 1
    Call ReplaceMod
    ; the launcher writes the players' colours into the mod folder, so users need the right to do that
    nsExec::Exec '"$SYSDIR\icacls.exe" "$ModDir" /grant *S-1-5-32-545:(OI)(CI)M /T /Q'
    Pop $0
    Return
  ${EndIf}

  !insertmacro WaitUntilClosed "" "noita.exe" "$(T_NOITA_OPEN)"
  !insertmacro WaitUntilClosed "" "noita_proxy.exe" "$(T_LAUNCHER_OPEN)"

  ; the mod first: if that fails, nothing else has changed
  CreateDirectory "$NoitaDir\mods"
  ClearErrors
  CreateDirectory "$NoitaDir\mods\setup_test.tmp"
  ${If} ${Errors}
    MessageBox MB_OK|MB_ICONINFORMATION "$(T_ADMIN)" /SD IDOK
    ExecShellWait "runas" "$EXEPATH" '/S /MODONLY /NOITA="$NoitaDir"'
  ${Else}
    RMDir "$NoitaDir\mods\setup_test.tmp"
    Call ReplaceMod
  ${EndIf}
  Call InstalledBuild
  ${If} $0 != "${VERSION} (${BUILD})"
    MessageBox MB_OK|MB_ICONSTOP "$(T_NOT_COPIED)" /SD IDOK
    Abort
  ${EndIf}

  SetOutPath "$INSTDIR\licenses"
  File "/oname=LICENSE-MIT.txt" "${LICENSES}/LICENSE-MIT"
  File "/oname=LICENSE-APACHE.txt" "${LICENSES}/LICENSE-APACHE"
  File "ABOUT.txt"
  SetOutPath "$INSTDIR" ; also the working folder of the shortcuts
  File "${LAUNCHER}/noita_proxy.exe"
  File "${LAUNCHER}/steam_api64.dll"
  Call WriteSettings

  CreateShortcut "$DESKTOP\${NAME}.lnk" "$INSTDIR\noita_proxy.exe"
  CreateShortcut "$SMPROGRAMS\${NAME}.lnk" "$INSTDIR\noita_proxy.exe"
  WriteUninstaller "$INSTDIR\uninstall.exe"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayName" "${NAME}"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayVersion" "${VERSION} (${BUILD})"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayIcon" "$INSTDIR\noita_proxy.exe"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "Publisher" "Noita Kirja (unofficial build of Noita Entangled Worlds)"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "NoitaDir" "$NoitaDir"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "UninstallString" '"$INSTDIR\uninstall.exe"'
  WriteRegStr HKCU "${UNINSTALL_KEY}" "QuietUninstallString" '"$INSTDIR\uninstall.exe" /S'
  WriteRegDWORD HKCU "${UNINSTALL_KEY}" "EstimatedSize" ${SIZE_KB}
  WriteRegDWORD HKCU "${UNINSTALL_KEY}" "NoModify" 1
  WriteRegDWORD HKCU "${UNINSTALL_KEY}" "NoRepair" 1

  ; an antivirus removes files a moment after they were written
  Sleep 1500
  StrCpy $0 ""
  !insertmacro Missing "$INSTDIR\noita_proxy.exe"
  !insertmacro Missing "$INSTDIR\steam_api64.dll"
  !insertmacro Missing "$ModDir\ewext.dll"
  !insertmacro Missing "$ModDir\NoitaPatcher\noitapatcher.dll"
  !insertmacro Missing "$ModDir\NoitaPatcher\noitapatcher\nsew\nsew_native.dll"
  ${If} $0 != ""
    MessageBox MB_OK|MB_ICONSTOP "$(T_MISSING)" /SD IDOK
    SetErrorLevel 5
    Abort
  ${EndIf}

  ; needed by noitapatcher.dll and nsew_native.dll ($SYSDIR is the 32-bit one here)
  ${IfNot} ${FileExists} "$SYSDIR\vcruntime140.dll"
  ${OrIfNot} ${FileExists} "$SYSDIR\msvcp140.dll"
    ${If} ${Cmd} `MessageBox MB_OKCANCEL|MB_ICONINFORMATION "$(T_VC)" /SD IDCANCEL IDOK`
      ExecShell "open" "${VC_URL}"
    ${EndIf}
  ${EndIf}
SectionEnd

; ---------------------------------------------------------------- last window

; the launcher can only switch the mod on after Noita was started once: 1 if that's still missing -> $0
Function NoitaNeverStarted
  StrCpy $0 0
  StrCpy $1 "$PROFILE\AppData\LocalLow\Nolla_Games_Noita"
  ${IfNot} ${FileExists} "$1\save_shared\config.xml"
  ${OrIfNot} ${FileExists} "$1\save00\mod_config.xml"
    StrCpy $0 1
  ${EndIf}
FunctionEnd

Function FinishPagePre
  ${If} $Updating = 1
    Abort ; the launcher opens instead
  ${EndIf}
  Call NoitaNeverStarted
  ${If} $0 = 1
    StrCpy $FinishText "$(T_FIRST)$\r$\n$\r$\n$(T_SAME)"
  ${Else}
    StrCpy $FinishText "$(T_START)$\r$\n$\r$\n$(T_SAME)"
  ${EndIf}
FunctionEnd

Function FinishPageShow
  !insertmacro Place $mui.FinishPage $mui.FinishPage.Text 120 45 200 104
  !insertmacro Place $mui.FinishPage $mui.FinishPage.Run 120 154 200 12
  Call NoitaNeverStarted
  ${If} $0 = 1
    ${NSD_Uncheck} $mui.FinishPage.Run
  ${EndIf}
FunctionEnd

Function StartLauncher
  SetOutPath "$INSTDIR"
  Exec '"$INSTDIR\noita_proxy.exe"'
FunctionEnd

Function .onInstSuccess
  ${If} $Updating = 1
    Call StartLauncher
  ${EndIf}
FunctionEnd

; ---------------------------------------------------------------- uninstall

Section "Uninstall"
  SetDetailsPrint none ; no file names here either
  !insertmacro WaitUntilClosed "un." "noita.exe" "$(T_NOITA_OPEN)"
  !insertmacro WaitUntilClosed "un." "noita_proxy.exe" "$(T_LAUNCHER_OPEN)"

  ; only the mod from this setup: another version (for example the official one) stays
  ReadRegStr $NoitaDir HKCU "${UNINSTALL_KEY}" "NoitaDir"
  ${If} $NoitaDir != ""
  ${AndIf} ${FileExists} "$NoitaDir\mods\quant.ew\${MARKER}"
    RMDir /r "$NoitaDir\mods\quant.ew"
  ${EndIf}

  Delete "$DESKTOP\${NAME}.lnk"
  Delete "$SMPROGRAMS\${NAME}.lnk"
  Delete "$INSTDIR\noita_proxy.exe"
  Delete "$INSTDIR\steam_api64.dll"
  Delete "$INSTDIR\ew_log.txt"
  Delete "$INSTDIR\ew_log_old.txt"
  Delete "$INSTDIR\licenses\LICENSE-MIT.txt"
  Delete "$INSTDIR\licenses\LICENSE-APACHE.txt"
  Delete "$INSTDIR\licenses\ABOUT.txt"
  RMDir "$INSTDIR\licenses"
  Delete "$INSTDIR\uninstall.exe"
  RMDir "$INSTDIR" ; stays if the player put something in there
  DeleteRegKey HKCU "${UNINSTALL_KEY}"
SectionEnd
