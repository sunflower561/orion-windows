@echo off
setlocal EnableExtensions
cd /d "%~dp0.."
if errorlevel 1 (
  echo ERROR: Cannot enter repository root. 1>&2
  exit /b 1
)

rem GitHub-hosted Windows runners can briefly lose connectivity to github.com.
rem Retry the pinned submodule checkout instead of failing on the first timeout.
set "ATTEMPT=1"
:retry
echo Initializing pinned public submodules (attempt %ATTEMPT% of 5)...
git -c http.version=HTTP/1.1 -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=60 submodule update --init external/vcpkg external/orion-gtk
if not errorlevel 1 goto verify

if "%ATTEMPT%"=="5" goto failed
set /a ATTEMPT+=1
set /a WAIT_SECONDS=ATTEMPT*10
echo Submodule checkout failed. Retrying in %WAIT_SECONDS% seconds...
timeout /t %WAIT_SECONDS% /nobreak >nul
goto retry

:verify
if not exist "external\vcpkg\bootstrap-vcpkg.bat" (
  echo ERROR: external\vcpkg submodule is missing or incomplete. 1>&2
  exit /b 1
)
if not exist "external\orion-gtk\.git" if not exist "external\orion-gtk\CMakeLists.txt" (
  echo ERROR: external\orion-gtk submodule is missing or incomplete. 1>&2
  exit /b 1
)
echo Verified both pinned public submodules.
exit /b 0

:failed
echo ERROR: Failed to initialize pinned public submodules after 5 attempts. 1>&2
exit /b 1
