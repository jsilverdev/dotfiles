@echo off
setlocal EnableExtensions
rem Migrate only the legacy empty .gitconfig.local.
set "CONFIG=%USERPROFILE%\.gitconfig.local"
if not exist "%CONFIG%" exit /b 0
for %%F in ("%CONFIG%") do if %%~zF GTR 0 exit /b 0

where ssh-add >nul 2>&1
if errorlevel 1 exit /b 0
ssh-add -l >nul 2>&1
if errorlevel 1 exit /b 0
git config --file "%CONFIG%" gpg.format ssh
if errorlevel 1 exit /b 1
git config --file "%CONFIG%" commit.gpgsign true
if errorlevel 1 exit /b 1
git config --file "%CONFIG%" tag.gpgsign true
exit /b %ERRORLEVEL%
