@echo off
setlocal
cd /d %~dp0..
call "%~dp0..\vsenv.bat" || exit /b 1

rem Build the complete packaged x64 solution. Release-Packaged maps the native
rem facade and CEF engine to Release, and maps OrionEngineWK to Release too.
rem The MSIX packaging project is separate; this job builds the unpackaged app
rem payload that publish.bat later stages into the portable distribution.
msbuild Orion.slnx -restore -p:Configuration=Release-Packaged -p:Platform=x64 -maxCpuCount || exit /b 1
