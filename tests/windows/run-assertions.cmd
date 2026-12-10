@echo off
setlocal EnableExtensions DisableDelayedExpansion

rem Common bootstrap/update assertions for the two Windows CI policies.
rem Never run unsigned PowerShell source directly under AllSigned.
set "STAGE=%~1"
if /I not "%STAGE%"=="bootstrap" if /I not "%STAGE%"=="update" goto usage
if not defined GITHUB_WORKSPACE goto missing_env
if not defined GITHUB_SHA goto missing_env
if not defined RUNNER_TEMP goto missing_env
if /I "%STAGE%"=="update" if not defined UPDATE_MARKER goto missing_env

set "REPO=%GITHUB_WORKSPACE%"
set "BRIDGE=%REPO%\scripts\windows\invoke-ps-script.cmd"

if /I "%DOTFILES_CI_POLICY%"=="normal" goto normal
if /I "%DOTFILES_CI_POLICY%"=="allsigned" goto allsigned
echo Unsupported DOTFILES_CI_POLICY: "%DOTFILES_CI_POLICY%" 1>&2
exit /b 2

:normal
if /I "%STAGE%"=="bootstrap" (
    pwsh.exe -NoProfile -File "%REPO%\tests\windows\assert-migration.ps1"
    if errorlevel 1 exit /b 1
)
pwsh.exe -NoProfile -File "%REPO%\tests\windows\assert-fonts.ps1" -RepoRoot "%REPO%"
if errorlevel 1 exit /b 1
if /I "%STAGE%"=="bootstrap" (
    pwsh.exe -NoProfile -File "%REPO%\tests\windows\assert-state.ps1" -RepoRoot "%REPO%" -ExpectedCommit "%GITHUB_SHA%"
) else (
    pwsh.exe -NoProfile -File "%REPO%\tests\windows\assert-state.ps1" -RepoRoot "%REPO%" -UpdateMarker "%UPDATE_MARKER%"
)
exit /b %ERRORLEVEL%

:allsigned
if /I "%STAGE%"=="bootstrap" (
    call "%BRIDGE%" "%REPO%\tests\windows\assert-migration.ps1"
    if errorlevel 1 exit /b 1
)
call "%BRIDGE%" "%REPO%\tests\windows\assert-fonts.ps1" -RepoRoot "%REPO%"
if errorlevel 1 exit /b 1
if /I "%STAGE%"=="bootstrap" (
    call "%BRIDGE%" "%REPO%\tests\windows\assert-allsigned.ps1" -RepoRoot "%REPO%" -ThumbprintFile "%RUNNER_TEMP%\dotfiles-cert-thumbprint.txt"
) else (
    call "%BRIDGE%" "%REPO%\tests\windows\assert-allsigned.ps1" -RepoRoot "%REPO%" -ThumbprintFile "%RUNNER_TEMP%\dotfiles-cert-thumbprint.txt" -UpdateMarker "%UPDATE_MARKER%"
)
exit /b %ERRORLEVEL%

:missing_env
echo Missing required CI environment variables for %STAGE% assertions. 1>&2
exit /b 2

:usage
echo Usage: %~nx0 bootstrap^|update 1>&2
exit /b 2
