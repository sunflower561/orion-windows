@echo off
setlocal
cd /d %~dp0..
call "%~dp0..\vsenv.bat" || exit /b 1

rem Build the complete packaged x64 solution. Release omits projects that are
rem mapped only in Release-Packaged, including OrionEngineWK and the MSIX package.
msbuild Orion.slnx -restore -p:Configuration=Release-Packaged -p:Platform=x64 -maxCpuCount || exit /b 1
