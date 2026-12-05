@echo off
title Launching SCENIX-H...
cd /d "%~dp0"
if exist "build\windows\x64\runner\Release\SCENIX-H.exe" (
    start "" "build\windows\x64\runner\Release\SCENIX-H.exe"
) else (
    echo SCENIX-H.exe not found! Run "flutter build windows --release" first.
    pause
)
