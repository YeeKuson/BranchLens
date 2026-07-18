@echo off
cd /d "%~dp0"
start "BranchLens" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0BranchLens.ps1"
