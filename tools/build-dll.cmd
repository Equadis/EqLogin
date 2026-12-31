@echo off
rem Builds dist\EqLogin.dll (32-bit, like the game) and the test host.
call "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars32.bat" >nul || exit /b 1
cd /d "%~dp0.."
if not exist dist mkdir dist
if not exist build mkdir build
cl /nologo /W4 /WX /O2 /MT /LD dll\eqlogin.c /Fobuild\ /Fedist\EqLogin.dll /link /IMPLIB:build\EqLogin.lib kernel32.lib advapi32.lib || exit /b 1
cl /nologo /W4 /WX /MT tests\dll_host.c /Fobuild\ /Febuild\dll_host.exe || exit /b 1
del dist\EqLogin.exp 2>nul
exit /b 0
