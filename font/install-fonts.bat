@echo off
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$f=(New-Object -ComObject Shell.Application).Namespace(0x14); Get-ChildItem -Filter *.otf -Recurse | ForEach-Object { $f.CopyHere($_.FullName, 0x10) }"
echo Done! Restart Figma Desktop (or refresh Figma in your browser).
pause
