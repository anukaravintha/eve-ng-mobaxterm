@echo off
setlocal EnableExtensions DisableDelayedExpansion
title EVE-NG MobaXterm Portable Installer

rem All package files are expected to be in this same folder.
rem %~dp0 makes this installer independent of the folder/user name.
set "PACKAGE_DIR=%~dp0"
set "VNC_SCRIPT=%PACKAGE_DIR%mobaxterm_vnc.vbs"
set "TELNET_SCRIPT=%PACKAGE_DIR%mobaxterm_telnet.vbs"
set "INSTALL_PS1=%PACKAGE_DIR%Install-MobaXtermTelnet.ps1"
set "TELNET_EXE=%PACKAGE_DIR%MobaXtermTelnet.exe"
set "PS_EXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
set "WSCRIPT=%SystemRoot%\System32\wscript.exe"
set "LOG_FILE=%PACKAGE_DIR%Install-EVE-NG-MobaXterm.log"
set "BACKUP_DIR=%LOCALAPPDATA%\EVE-NG\Registry-Backups"

>"%LOG_FILE%" echo EVE-NG MobaXterm installation started %DATE% %TIME%
if errorlevel 1 (
    echo ERROR: Cannot write the installer log in:
    echo "%PACKAGE_DIR%"
    echo Move the package to a folder where your Windows user can write files.
    pause
    exit /b 1
)
call :log "Package directory: %PACKAGE_DIR%"
call :log "Checking required package files..."

if not exist "%VNC_SCRIPT%" (
    set "ERROR_REASON=Missing mobaxterm_vnc.vbs in the package folder."
    goto :fail
)
if not exist "%TELNET_SCRIPT%" (
    set "ERROR_REASON=Missing mobaxterm_telnet.vbs in the package folder."
    goto :fail
)
if not exist "%INSTALL_PS1%" (
    set "ERROR_REASON=Missing Install-MobaXtermTelnet.ps1 in the package folder."
    goto :fail
)
if not exist "%PS_EXE%" (
    set "ERROR_REASON=Windows PowerShell 5.1 was not found."
    goto :fail
)
if not exist "%WSCRIPT%" (
    set "ERROR_REASON=Windows Script Host (wscript.exe) was not found."
    goto :fail
)

call :log "All required files are present."

rem Registry backups are stored under LocalAppData, not beside the package.
rem If backup storage is unavailable, log a warning and continue safely.
if not exist "%BACKUP_DIR%" md "%BACKUP_DIR%" >nul 2>&1
if not exist "%BACKUP_DIR%" (
    set "BACKUP_DIR=%TEMP%\EVE-NG-MobaXterm-Registry-Backups"
    if not exist "%BACKUP_DIR%" md "%BACKUP_DIR%" >nul 2>&1
)
if exist "%BACKUP_DIR%" (
    call :log "Registry backup directory: %BACKUP_DIR%"
    call :backup_key "HKCU\Software\Classes\vnc" "vnc-current-user"
    call :backup_key "HKCU\Software\Classes\telnet" "telnet-current-user"
    call :backup_key "HKCU\Software\Classes\MobaXterm.Telnet" "mobaxterm-telnet-progid"
    call :backup_key "HKCU\Software\MobaXtermTelnet" "mobaxterm-telnet-capabilities"
    call :backup_key "HKCU\Software\Microsoft\Windows\CurrentVersion\App Paths\MobaXterm.exe" "mobaxterm-app-path"
    call :backup_key "HKCU\Software\RegisteredApplications" "registered-applications"
) else (
    call :log "WARNING: Could not create a registry backup folder. Continuing without registry exports."
)

call :log "[1/3] Building and registering the native MobaXterm Telnet application..."
call :log "Starting Windows PowerShell 5.1 installer."
"%PS_EXE%" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%INSTALL_PS1%" >>"%LOG_FILE%" 2>&1
set "PS_EXIT=%ERRORLEVEL%"
call :log "PowerShell installer exit code: %PS_EXIT%"
if not "%PS_EXIT%"=="0" (
    set "ERROR_REASON=The Telnet application builder failed. Review Install-MobaXtermTelnet.log if present, and the main installer log."
    goto :fail
)
if not exist "%TELNET_EXE%" (
    set "ERROR_REASON=PowerShell returned success but MobaXtermTelnet.exe was not created in the package folder."
    goto :fail
)
call :log "Native Telnet application was created: %TELNET_EXE%"

call :log "[2/3] Registering the VNC URL handler for the current Windows user..."
reg add "HKCU\Software\Classes\vnc" /ve /t REG_SZ /d "URL:VNC Protocol" /f >>"%LOG_FILE%" 2>&1
if errorlevel 1 goto :regerror
reg add "HKCU\Software\Classes\vnc" /v "URL Protocol" /t REG_SZ /d "" /f >>"%LOG_FILE%" 2>&1
if errorlevel 1 goto :regerror
reg add "HKCU\Software\Classes\vnc\shell\open\command" /ve /t REG_SZ /d "\"%WSCRIPT%\" \"%VNC_SCRIPT%\" \"%%1\"" /f >>"%LOG_FILE%" 2>&1
if errorlevel 1 goto :regerror
call :log "VNC protocol handler registered."

call :log "[3/3] Registering the Telnet protocol fallback and Open With entry..."
reg add "HKCU\Software\Classes\telnet" /ve /t REG_SZ /d "URL:Telnet Protocol" /f >>"%LOG_FILE%" 2>&1
if errorlevel 1 goto :regerror
reg add "HKCU\Software\Classes\telnet" /v "URL Protocol" /t REG_SZ /d "" /f >>"%LOG_FILE%" 2>&1
if errorlevel 1 goto :regerror
rem The shell command is a fallback only. Windows' selected UserChoice remains user-controlled.
reg add "HKCU\Software\Classes\telnet\shell\open\command" /ve /t REG_SZ /d "\"%TELNET_EXE%\" \"%%1\"" /f >>"%LOG_FILE%" 2>&1
if errorlevel 1 goto :regerror
call :log "Telnet protocol fallback registered."

call :log "SUCCESS: EVE-NG + MobaXterm installation completed."
echo.
echo ============================================================
echo SUCCESS: EVE-NG + MobaXterm integration installed.
echo ============================================================
echo.
echo Package folder: "%PACKAGE_DIR%"
echo VNC launcher:   "%VNC_SCRIPT%"
echo Telnet app:     "%TELNET_EXE%"
echo Telnet fallback:"%TELNET_SCRIPT%"
if exist "%BACKUP_DIR%" echo Registry backups: "%BACKUP_DIR%"
echo Installer log:  "%LOG_FILE%"
echo.
echo NEXT STEP:
echo Open Windows Settings ^> Apps ^> Default apps, search TELNET,
echo and select "MobaXterm Telnet" once if it is not already selected.
echo.
echo If you move this package folder later, run this BAT again.
echo This installer changes the current Windows user's settings only.
echo.
pause
exit /b 0

:backup_key
set "BK_KEY=%~1"
set "BK_NAME=%~2"
reg query "%BK_KEY%" >nul 2>&1
if errorlevel 1 (
    call :log "Backup skipped; key does not exist: %BK_KEY%"
    exit /b 0
)
set "BK_FILE=%BACKUP_DIR%\%BK_NAME%-%COMPUTERNAME%-%RANDOM%-%RANDOM%.reg"
reg export "%BK_KEY%" "%BK_FILE%" /y >>"%LOG_FILE%" 2>&1
if errorlevel 1 (
    call :log "WARNING: Could not export registry key: %BK_KEY%"
) else (
    call :log "Backed up registry key: %BK_KEY%"
)
exit /b 0

:regerror
set "ERROR_REASON=A registry update failed. See the main installer log for details."
goto :fail

:fail
call :log "ERROR: %ERROR_REASON%"
echo.
echo INSTALLATION FAILED:
echo %ERROR_REASON%
echo.
echo Full log: "%LOG_FILE%"
if exist "%PACKAGE_DIR%Install-MobaXtermTelnet.log" echo PowerShell log: "%PACKAGE_DIR%Install-MobaXtermTelnet.log"
echo No antivirus exclusions or protection changes are required.
echo.
echo ---- Installer log ----
if exist "%LOG_FILE%" type "%LOG_FILE%"
echo -----------------------
echo.
pause
exit /b 1

:log
echo %~1
echo %DATE% %TIME%  %~1>>"%LOG_FILE%"
exit /b 0
