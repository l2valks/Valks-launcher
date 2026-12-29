@echo off
chcp 65001 >nul
title VALKS FOREVER Launcher
color 0E
echo ============================================
echo            VALKS FOREVER
echo         PvP x999 - Classic 2.5
echo ============================================
echo.

set "PATCH=%~dp0"
set "CLIENT="

rem 1) Launcher is already inside the client folder
if exist "%PATCH%system\L2.exe" set "CLIENT=%PATCH%"

rem 2) Common client locations
if not defined CLIENT if exist "C:\L2Valks\Classic_Client\Classic_Interlude_Client_NA-110\system\L2.exe" set "CLIENT=C:\L2Valks\Classic_Client\Classic_Interlude_Client_NA-110\"
if not defined CLIENT if exist "C:\Lineage II Classic\system\L2.exe" set "CLIENT=C:\Lineage II Classic\"
if not defined CLIENT if exist "C:\Games\Lineage II Classic\system\L2.exe" set "CLIENT=C:\Games\Lineage II Classic\"

rem 3) Ask the player where the client is
if not defined CLIENT (
  echo Не намерих клиента автоматично.
  echo Плъзни папката на Lineage II Classic клиента тук и натисни Enter,
  echo или напиши пътя до нея. Пример: D:\Games\Lineage2Classic
  echo.
  set /p "CLIENT=Папка на клиента: "
  set "CLIENT=%CLIENT:"=%"
  if not "%CLIENT:~-1%"=="\" set "CLIENT=%CLIENT%\"
)

if not exist "%CLIENT%system\L2.exe" (
  echo.
  echo ГРЕШКА: В тази папка няма system\L2.exe
  echo Трябва ти Lineage II Classic 2.5 клиент, протокол 110.
  pause
  exit /b 1
)

echo Клиент: %CLIENT%
echo Слагам VALKS пача...
if not exist "%CLIENT%system" mkdir "%CLIENT%system"
if not exist "%CLIENT%SysTextures" mkdir "%CLIENT%SysTextures"
xcopy /Y /Q /C "%PATCH%system\*.*" "%CLIENT%system\" >nul
xcopy /Y /Q /C "%PATCH%SysTextures\*.*" "%CLIENT%SysTextures\" >nul

rem Unblock game/guard so Windows shows no security warning
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-ChildItem -LiteralPath '%CLIENT%system' -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in '.exe','.dll' } | Unblock-File -ErrorAction SilentlyContinue; Get-ChildItem -LiteralPath '%PATCH%' -Recurse -File -ErrorAction SilentlyContinue | Unblock-File -ErrorAction SilentlyContinue"
echo Стартирам VALKS връзката...
start "VALKS PROXY" powershell -NoProfile -ExecutionPolicy Bypass -File "%PATCH%VALKS-PROXY.ps1"
timeout /t 3 /nobreak >nul
set "SEE_MASK_NOZONECHECKS=1"
echo Стартирам VALKS GUARD + играта...
if exist "%CLIENT%system\ValksGuard.exe" (
  start "" /D "%CLIENT%system" "%CLIENT%system\ValksGuard.exe"
) else (
  start "" /D "%CLIENT%system" "%CLIENT%system\L2.exe"
)
exit /b 0
