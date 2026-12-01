@echo off
setlocal
set "PAS_GODOT=D:\games\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"
if not exist "%PAS_GODOT%" set "PAS_GODOT=godot"
if "%~1"=="" (
    "%PAS_GODOT%" --headless --path "%~dp0." --script res://tests/pas_bot.gd
) else (
    "%PAS_GODOT%" --headless --path "%~dp0." --script res://tests/pas_bot.gd -- %*
)
set "PAS_BOT_EXIT=%ERRORLEVEL%"
if not "%PAS_BOT_EXIT%"=="0" (
    echo PAS bot stopped with exit code %PAS_BOT_EXIT%.
    pause
)
exit /b %PAS_BOT_EXIT%
