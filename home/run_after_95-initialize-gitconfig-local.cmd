@echo off
setlocal EnableExtensions
rem Initialize only configs with no Git entries; preserve existing settings.
set "CONFIG=%USERPROFILE%\.gitconfig.local"
if not exist "%CONFIG%" exit /b 0
git config --no-includes --file "%CONFIG%" --list >nul 2>&1
if errorlevel 1 exit /b 0
for /f "delims=" %%L in ('git config --no-includes --file "%CONFIG%" --list') do exit /b 0

where ssh-add >nul 2>&1
if errorlevel 1 exit /b 0
(call ssh-add -l) >nul 2>&1
if errorlevel 1 exit /b 0
git config --file "%CONFIG%" gpg.format ssh
if errorlevel 1 exit /b 1
git config --file "%CONFIG%" commit.gpgsign true
if errorlevel 1 exit /b 1
git config --file "%CONFIG%" tag.gpgsign true
exit /b %ERRORLEVEL%
