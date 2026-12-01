@echo off
setlocal EnableExtensions
rem Configure SSH signing without removing existing Git settings.
set "CONFIG=%USERPROFILE%\.gitconfig.local"
if not exist "%CONFIG%" exit /b 0
git config --no-includes --file "%CONFIG%" --list >nul 2>&1
if errorlevel 1 exit /b 0

where ssh-add >nul 2>&1
if errorlevel 1 exit /b 0
(call ssh-add -l) >nul 2>&1
if errorlevel 1 exit /b 0
git config --file "%CONFIG%" --replace-all gpg.format ssh
if errorlevel 1 exit /b 1
git config --file "%CONFIG%" --replace-all commit.gpgsign true
if errorlevel 1 exit /b 1
git config --file "%CONFIG%" --replace-all tag.gpgsign true
exit /b %ERRORLEVEL%
