@echo off
setlocal
cd /d "%~dp0"
node "tool\serve.cjs" --open
if errorlevel 1 pause
