@echo off
chcp 65001 >nul
title VALKS FOREVER Launcher
cd /d "%~dp0"
echo ============================================
echo            VALKS FOREVER Launcher V24
echo ============================================
echo.
if not exist "%~dp0VALKS-LAUNCHER.ps1" (
  echo GRESHKA: Lipsva VALKS-LAUNCHER.ps1
  echo Razarhivirai CELIYA zip v edna papka, naprimer C:\VALKS
  echo Ne startirai samo .bat faila ot zip-a!
  pause
  exit /b 1
)
if not exist "%~dp0VALKS-PROXY.ps1" (
  echo GRESHKA: Lipsva VALKS-PROXY.ps1
  echo Razarhivirai CELIYA zip v C:\VALKS i opitai pak.
  pause
  exit /b 1
)
echo Startiram launchera... izchakaj.
set "SEE_MASK_NOZONECHECKS=1"
set "VALKSROOT=%~dp0"
rem Unblock everything (Mark-of-the-Web) so Windows shows no security warning for launcher/guard/game
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-ChildItem -LiteralPath $env:VALKSROOT -Recurse -File -ErrorAction SilentlyContinue | Unblock-File -ErrorAction SilentlyContinue; $c='C:\L2Valks\Classic_Client\Classic_Interlude_Client_NA-110\system'; if (Test-Path $c) { Get-ChildItem -LiteralPath $c -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in '.exe','.dll' } | Unblock-File -ErrorAction SilentlyContinue }"
powershell -NoProfile -STA -ExecutionPolicy Bypass -Command "& (Join-Path $env:VALKSROOT 'VALKS-LAUNCHER.ps1')"
set ERR=%ERRORLEVEL%
if exist "%~dp0VALKS-LOG.txt" type "%~dp0VALKS-LOG.txt"
echo.
if not "%ERR%"=="0" (
  echo GRESHKA kod %ERR%. Snimai tozi prozorec i VALKS-LOG.txt
  pause
)
rem Normal close (PLAY started the game): exit silently, no pause window.
exit /b 0
