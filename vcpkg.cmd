@echo off
rem Wrapper that runs vcpkg.exe with reproducible VS-bundled tools in PATH.

call "%~dp0scripts\ensure_vcpkg.bat" || exit /b 1

call "%~dp0vsenv.bat" || exit /b 1

rem Use a local binary cache by default; CI may override this with an Actions cache path.
if not defined VCPKG_DEFAULT_BINARY_CACHE set "VCPKG_DEFAULT_BINARY_CACHE=%~dp0external\vcpkg\binary_cache"
if not exist "%VCPKG_DEFAULT_BINARY_CACHE%" mkdir "%VCPKG_DEFAULT_BINARY_CACHE%"

rem Never contact the former Kagi-only GCS binary cache.
if defined VCPKG_BINARY_SOURCES (
    echo Using explicitly configured VCPKG_BINARY_SOURCES.
) else (
    set "VCPKG_BINARY_SOURCES=clear;files,%VCPKG_DEFAULT_BINARY_CACHE%,readwrite"
)

set VCPKG_FORCE_DOWNLOADED_BINARIES=1

"%~dp0external\vcpkg\vcpkg.exe" %* --z-tool-data-file="%~dp0vcpkg-tools.json"
exit /b %errorlevel%
