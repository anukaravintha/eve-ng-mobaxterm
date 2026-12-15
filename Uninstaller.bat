@echo off
setlocal EnableExtensions DisableDelayedExpansion
title EVE-NG MobaXterm Portable Uninstaller

rem Run this file from the same package folder that was used for installation.
rem It only modifies the current Windows user's HKCU registrations.
set "PACKAGE_DIR=%~dp0"
set "TELNET_EXE=%PACKAGE_DIR%MobaXtermTelnet.exe"
set "BACKUP_DIR=%LOCALAPPDATA%\EVE-NG\Registry-Backups"
set "FALLBACK_BACKUP_DIR=%TEMP%\EVE-NG-MobaXterm-Registry-Backups"
set "ROLLBACK_DIR=%LOCALAPPDATA%\EVE-NG\Uninstall-Backups"
set "LOG_FILE=%PACKAGE_DIR%Uninstall-EVE-NG-MobaXterm.log"
set "FAILURES=0"

>"%LOG_FILE%" echo EVE-NG MobaXterm uninstallation started %DATE% %TIME%
call :log "Package directory: %PACKAGE_DIR%"

echo.
echo ============================================================
echo       EVE-NG MobaXterm Portable Uninstaller
echo ============================================================
echo.
echo This will remove the MobaXterm VNC and Telnet registrations
echo and the generated MobaXtermTelnet.exe from this package folder.
echo.
echo Where a pre-install registry backup exists, the original
echo current-user registry key will be restored.
echo.
echo The original VNC/TelNET client programs are NOT uninstalled.
echo Your MobaXterm installation and its settings are NOT removed.
echo Windows' protected TELNET UserChoice setting is NOT modified.
echo.
echo Registry backups and source scripts will be retained.
echo.
choice /C YN /N /M "Continue with uninstall? [Y/N]: "
if errorlevel 2 goto :cancelled

rem Save the current integration state before restoring the pre-install snapshot.
if not exist "%ROLLBACK_DIR%" md "%ROLLBACK_DIR%" >nul 2>&1
if exist "%ROLLBACK_DIR%" (
    call :snapshot_key "HKCU\Software\Classes\vnc" "current-vnc"
    call :snapshot_key "HKCU\Software\Classes\telnet" "current-telnet"
    call :snapshot_key "HKCU\Software\Classes\MobaXterm.Telnet" "current-mobaxterm-telnet-progid"
    call :snapshot_key "HKCU\Software\MobaXtermTelnet" "current-mobaxterm-telnet-capabilities"
    call :snapshot_key "HKCU\Software\Microsoft\Windows\CurrentVersion\App Paths\MobaXterm.exe" "current-mobaxterm-app-path"
) else (
    call :log "WARNING: Could not create uninstall rollback folder: %ROLLBACK_DIR%"
)

 echo.
echo [1/5] Restoring the previous VNC protocol registration...
call :restore_or_remove "HKCU\Software\Classes\vnc" "vnc-current-user" "VNC"

echo [2/5] Restoring the previous Telnet protocol registration...
call :restore_or_remove "HKCU\Software\Classes\telnet" "telnet-current-user" "TELNET"

echo [3/5] Removing the MobaXterm Telnet application registration...
call :restore_or_remove "HKCU\Software\Classes\MobaXterm.Telnet" "mobaxterm-telnet-progid" "DELETE"
call :restore_or_remove "HKCU\Software\MobaXtermTelnet" "mobaxterm-telnet-capabilities" "DELETE"
call :restore_or_remove "HKCU\Software\Microsoft\Windows\CurrentVersion\App Paths\MobaXterm.exe" "mobaxterm-app-path" "KEEP"
reg delete "HKCU\Software\RegisteredApplications" /v "MobaXterm Telnet" /f >>"%LOG_FILE%" 2>&1
if errorlevel 1 (
    call :log "RegisteredApplications value was not present or could not be removed."
) else (
    call :log "Removed RegisteredApplications value: MobaXterm Telnet"
)

echo [4/5] Removing the generated native Telnet launcher...
if exist "%TELNET_EXE%" (
    del /f /q "%TELNET_EXE%" >>"%LOG_FILE%" 2>&1
    if exist "%TELNET_EXE%" (
        call :log "ERROR: Could not remove generated executable: %TELNET_EXE%"
        set "FAILURES=1"
    ) else (
        call :log "Removed generated executable: %TELNET_EXE%"
    )
) else (
    call :log "Generated native Telnet executable was not present in the package folder."
)

echo [5/5] Finalizing...
call :log "Source VBS/PS1/BAT files, logs, and registry backups were retained."

echo.
if "%FAILURES%"=="0" (
    call :log "SUCCESS: EVE-NG MobaXterm registrations were removed/restored."
    echo ============================================================
    echo SUCCESS: EVE-NG MobaXterm integration uninstalled.
    echo ============================================================
) else (
    call :log "WARNING: Uninstallation completed with one or more errors."
    echo ============================================================
    echo WARNING: Uninstallation completed with errors.
    echo Review the log below.
    echo ============================================================
)
echo.
echo Uninstall log: "%LOG_FILE%"
echo Registry rollback snapshots: "%ROLLBACK_DIR%"
echo Original installation backups retained: "%BACKUP_DIR%"
echo.
echo IMPORTANT:
echo Windows' protected TELNET default-app choice was not changed.
echo If TELNET still selects MobaXterm Telnet, open Windows Settings ^> Apps ^> Default apps ^> TELNET and choose another client.
echo.
echo The package source files remain in this folder. MobaXterm itself was not removed.
echo.
start "" "ms-settings:defaultapps" >nul 2>&1
pause
exit /b %FAILURES%

:restore_or_remove
set "TARGET_KEY=%~1"
set "BACKUP_PREFIX=%~2"
set "FOUND_BACKUP="

rem Installer backup names contain a random suffix. Use the oldest matching
rem snapshot, which represents the state captured before the first installation.
if exist "%BACKUP_DIR%" (
    for /f "delims=" %%F in ('dir /b /a-d /o:d "%BACKUP_DIR%\%BACKUP_PREFIX%-*.reg" 2^>nul') do if not defined FOUND_BACKUP set "FOUND_BACKUP=%BACKUP_DIR%\%%F"
)
if not defined FOUND_BACKUP (
    if exist "%FALLBACK_BACKUP_DIR%" (
        for /f "delims=" %%F in ('dir /b /a-d /o:d "%FALLBACK_BACKUP_DIR%\%BACKUP_PREFIX%-*.reg" 2^>nul') do if not defined FOUND_BACKUP set "FOUND_BACKUP=%FALLBACK_BACKUP_DIR%\%%F"
    )
)

if defined FOUND_BACKUP (
    call :log "Restoring %TARGET_KEY% from: %FOUND_BACKUP%"
    reg delete "%TARGET_KEY%" /f >nul 2>&1
    reg import "%FOUND_BACKUP%" >>"%LOG_FILE%" 2>&1
    if errorlevel 1 (
        call :log "ERROR: Registry restore failed for %TARGET_KEY%"
        set "FAILURES=1"
    ) else (
        call :log "Restored registry key: %TARGET_KEY%"
    )
) else (
    call :log "No pre-install backup found for %TARGET_KEY%; applying conservative cleanup."
    if /i "%~3"=="VNC" (
        reg query "HKCU\Software\Classes\vnc\shell\open\command" /ve 2>nul | findstr /i /c:"mobaxterm_vnc.vbs" >nul
        if not errorlevel 1 (
            reg delete "HKCU\Software\Classes\vnc\shell\open\command" /f >>"%LOG_FILE%" 2>&1
            call :log "Removed the package VNC command; left other VNC protocol values intact."
        ) else (
            call :log "VNC command did not match this package; left it unchanged."
        )
    ) else if /i "%~3"=="TELNET" (
        reg query "HKCU\Software\Classes\telnet\shell\open\command" /ve 2>nul | findstr /i /c:"MobaXtermTelnet.exe" /c:"mobaxterm_telnet.vbs" >nul
        if not errorlevel 1 (
            reg delete "HKCU\Software\Classes\telnet\shell\open\command" /f >>"%LOG_FILE%" 2>&1
            call :log "Removed the package Telnet command; left other Telnet protocol values intact."
        ) else (
            call :log "Telnet command did not match this package; left it unchanged."
        )
        reg delete "HKCU\Software\Classes\telnet\OpenWithProgids" /v "MobaXterm.Telnet" /f >>"%LOG_FILE%" 2>&1
    ) else if /i "%~3"=="DELETE" (
        reg delete "%TARGET_KEY%" /f >>"%LOG_FILE%" 2>&1
        call :log "Removed package-specific registry key: %TARGET_KEY%"
    ) else if /i "%~3"=="KEEP" (
        call :log "No backup found for App Paths; left this shared MobaXterm lookup entry unchanged for safety."
    )
)
exit /b 0

:snapshot_key
reg query "%~1" >nul 2>&1
if errorlevel 1 exit /b 0
set "SNAPSHOT_FILE=%ROLLBACK_DIR%\%~2-%COMPUTERNAME%-%RANDOM%-%RANDOM%.reg"
reg export "%~1" "%SNAPSHOT_FILE%" /y >>"%LOG_FILE%" 2>&1
if errorlevel 1 call :log "WARNING: Could not snapshot current key: %~1"
exit /b 0

:log
echo %DATE% %TIME%  %~1>>"%LOG_FILE%"
exit /b 0

:cancelled
echo.
echo Uninstallation cancelled. No registry changes were made.
call :log "Uninstallation cancelled by user."
pause
exit /b 0
