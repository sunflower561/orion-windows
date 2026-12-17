@echo off
setlocal
cd /d %~dp0..
call "%~dp0..\vsenv.bat" || exit /b 1

rem Build the complete packaged x64 solution. Release-Packaged maps the native
rem facade and CEF engine to Release, and maps OrionEngineWK to Release too.
rem The MSIX packaging project is separate; this job builds the unpackaged app
rem payload that publish.bat later stages into the portable distribution.
rem Serialize the solution build: shared generated projects and the CEF setup target
rem can be reached through multiple project-reference paths in this solution.
rem Parallel MSBuild caused concurrent writes to the same PDB and .obj files.
msbuild Orion.slnx -restore -p:Configuration=Release-Packaged -p:Platform=x64 -p:AppxPackageSigningEnabled=false -maxCpuCount:1 || exit /b 1
