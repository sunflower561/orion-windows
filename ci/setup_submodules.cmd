@echo off
setlocal
cd /d %~dp0..
git submodule update --init external/vcpkg external/orion-gtk || exit /b
if not exist external\vcpkg\bootstrap-vcpkg.bat (
  echo ERROR: external\vcpkg submodule is missing or incomplete. 1>&2
  exit /b 1
)
