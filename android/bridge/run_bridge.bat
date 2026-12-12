@echo off
cd /d %~dp0
chcp 65001 >nul
echo ====================================================
echo   N3ON SNIPER - Windows MT5 Remote Bridge (Android)
echo ====================================================
python mt5_bridge.py %*
pause
